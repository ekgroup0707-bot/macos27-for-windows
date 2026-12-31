package main

// iPad からの操作を、VM の USB キーボードとタブレットの動きにする。

import (
	"log"
	"strings"
	"sync"
	"time"
)

type Ev struct {
	kind string // key, btn, abs
	name string
	down bool
	x, y int // 0 から 0x7fff
}

func (e Ev) json() []any {
	switch e.kind {
	case "key":
		return []any{map[string]any{"type": "key", "data": map[string]any{"down": e.down, "key": map[string]any{"type": "qcode", "data": e.name}}}}
	case "btn":
		return []any{map[string]any{"type": "btn", "data": map[string]any{"down": e.down, "button": e.name}}}
	}
	axis := func(a string, v int) any {
		return map[string]any{"type": "abs", "data": map[string]any{"axis": a, "value": v}}
	}
	return []any{axis("x", e.x), axis("y", e.y)}
}

func (e Ev) wheel() bool { return strings.HasPrefix(e.name, "wheel") }

// QEMU の USB キーボードの待ち行列 (16個) を何個使うか
func (e Ev) slots() float64 {
	if e.kind != "key" {
		return 0
	}
	switch e.name {
	case "meta_l", "meta_r", "alt_r", "ctrl_r", "left", "right", "up", "down", "home", "end", "pgup", "pgdn", "insert", "delete":
		return 2
	}
	return 1
}

const (
	keyQueue   = 12.0  // 行列に入れておく上限
	keysPerSec = 100.0 // macOS が1秒に取り出す数
)

type Input struct {
	vm     *VM
	mu     sync.Mutex
	queue  [][]Ev // 1つが1回の input-send-event
	wake   chan struct{}
	down   map[string]Ev
	queued float64
	at     time.Time
	last   time.Time // 最後に操作が来た時刻
	drop   func()    // 送った直後に呼ぶ (画面をすぐ撮り直す)
}

func newInput(vm *VM) *Input {
	return &Input{vm: vm, wake: make(chan struct{}, 1), down: map[string]Ev{}, at: time.Now(), drop: func() {}}
}

// add は groups を順番に送る。続けて来た移動だけの組は、最後の1つにまとめる
func (in *Input) add(groups ...[]Ev) {
	in.mu.Lock()
	for _, g := range groups {
		n := len(in.queue)
		if n > 0 && len(g) == 1 && g[0].kind == "abs" && len(in.queue[n-1]) == 1 && in.queue[n-1][0].kind == "abs" {
			in.queue[n-1] = g
			continue
		}
		if n > 20000 {
			break
		}
		in.queue = append(in.queue, g)
	}
	in.last = time.Now()
	in.mu.Unlock()
	select {
	case in.wake <- struct{}{}:
	default:
	}
}

// release は押したままのものを全部離す
func (in *Input) release() {
	in.mu.Lock()
	var up [][]Ev
	// まだ送っていない押下も数に入れるため、行列は残したまま後ろに足す
	held := map[string]Ev{}
	for k, e := range in.down {
		held[k] = e
	}
	for _, g := range in.queue {
		for _, e := range g {
			track(held, e)
		}
	}
	for _, e := range held {
		e.down = false
		up = append(up, []Ev{e})
	}
	in.mu.Unlock()
	if up != nil {
		in.add(up...)
	}
}

func track(held map[string]Ev, e Ev) {
	if e.kind == "abs" || e.wheel() {
		return
	}
	if e.down {
		held[e.kind+e.name] = e
	} else {
		delete(held, e.kind+e.name)
	}
}

func (in *Input) idle() time.Duration {
	in.mu.Lock()
	defer in.mu.Unlock()
	return time.Since(in.last)
}

// 次に送る組と、待つ時間
func (in *Input) take() ([]Ev, time.Duration) {
	in.mu.Lock()
	defer in.mu.Unlock()
	if len(in.queue) == 0 {
		return nil, 0
	}
	now := time.Now()
	in.queued = max(0, in.queued-now.Sub(in.at).Seconds()*keysPerSec)
	in.at = now
	g := in.queue[0]
	n := 0.0
	for _, e := range g {
		n += e.slots()
	}
	if in.queued > 0 && in.queued+n > keyQueue {
		return nil, 10 * time.Millisecond
	}
	in.queued += n
	in.queue = in.queue[1:]
	for _, e := range g {
		track(in.down, e)
	}
	return g, 0
}

func (in *Input) run() {
	var pointer time.Time
	for range in.wake {
		for {
			g, wait := in.take()
			if wait > 0 {
				time.Sleep(wait)
				continue
			}
			if g == nil {
				break
			}
			if g[0].kind != "key" {
				if time.Since(pointer) > 2*time.Second {
					in.vm.homeCursor()
				}
				pointer = time.Now()
			}
			if err := in.vm.send(g); err != nil {
				log.Printf("操作を送れない: %v", err)
				if _, ok := err.(qmpError); !ok { // VMが居ない。残りは捨てる
					in.mu.Lock()
					in.queue, in.down = nil, map[string]Ev{}
					in.mu.Unlock()
				}
			}
			in.drop()
		}
	}
}

func key(name string, down bool) Ev { return Ev{kind: "key", name: name, down: down} }

// tap は mods を押したまま name を1回押す
func tap(name string, mods ...string) [][]Ev {
	var g []Ev
	for _, m := range mods {
		g = append(g, key(m, true))
	}
	g = append(g, key(name, true), key(name, false))
	for i := len(mods) - 1; i >= 0; i-- {
		g = append(g, key(mods[i], false))
	}
	return [][]Ev{g}
}

const plain = "`1234567890-=[]\\;',./"
const shifted = "~!@#$%^&*()_+{}|:\"<>?"

var plainNames = []string{"grave_accent", "1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "minus", "equal",
	"bracket_left", "bracket_right", "backslash", "semicolon", "apostrophe", "comma", "dot", "slash"}

// charKey は c を打つ US キーボードのキー
func charKey(c rune) (name string, shift, ok bool) {
	switch {
	case c >= 'a' && c <= 'z', c >= '0' && c <= '9':
		return string(c), false, true
	case c >= 'A' && c <= 'Z':
		return strings.ToLower(string(c)), true, true
	case c == ' ':
		return "spc", false, true
	case c == '\n':
		return "ret", false, true
	case c == '\t':
		return "tab", false, true
	}
	if c < 128 && c > 32 {
		if i := strings.IndexRune(plain, c); i >= 0 {
			return plainNames[i], false, true
		}
		if i := strings.IndexRune(shifted, c); i >= 0 {
			return plainNames[i], true, true
		}
	}
	return "", false, false
}

// typed は text を打つ。打てない文字があれば ok は false で、何も返さない
func typed(text string) (groups [][]Ev, ok bool) {
	text = strings.NewReplacer("\r\n", "\n", "\r", "\n", "‘", "'", "’", "'", "“", "\"", "”", "\"").Replace(text)
	for _, c := range text {
		name, shift, ok := charKey(c)
		if !ok {
			return nil, false
		}
		if shift {
			groups = append(groups, tap(name, "shift")...)
		} else {
			groups = append(groups, tap(name)...)
		}
	}
	return groups, true
}

// iPad から来てよいキーの名前
var qcodes = map[string]bool{}

func init() {
	for _, k := range plainNames {
		qcodes[k] = true
	}
	for c := 'a'; c <= 'z'; c++ {
		qcodes[string(c)] = true
	}
	for _, k := range strings.Fields("spc ret tab esc backspace delete insert home end pgup pgdn left right up down " +
		"shift shift_r ctrl ctrl_r alt alt_r meta_l meta_r caps_lock f1 f2 f3 f4 f5 f6 f7 f8 f9 f10 f11 f12 " +
		"lang1 lang2 ro yen less kp_0 kp_1 kp_2 kp_3 kp_4 kp_5 kp_6 kp_7 kp_8 kp_9 kp_add kp_subtract kp_multiply kp_divide kp_decimal kp_enter") {
		qcodes[k] = true
	}
}
