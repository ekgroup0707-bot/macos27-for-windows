package main

// QEMU の QMP ソケットとのやりとり。QEMU は同時に1人しか相手にしないので、
// 1回ごとにつなぎ直して、reims-ctl の stop などが割り込めるようにする。

import (
	"bufio"
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"
)

type qmpError struct{ desc string }

func (e qmpError) Error() string { return e.desc }

type VM struct {
	dir    string // VM のフォルダ
	socket string // テスト用に直接決めるとき
	device string // 画面の機器の名前。空なら最初の画面
	mu     sync.Mutex
}

func fnv1a(b []byte) string {
	h := uint64(0xcbf29ce484222325)
	for _, c := range b {
		h = (h ^ uint64(c)) * 0x100000001b3
	}
	return fmt.Sprintf("%016x", h)
}

// reims-ctl と同じ決め方でソケットを探す (vm.rs の qmp_socket_outside)
func (v *VM) path() string {
	if v.socket != "" {
		return v.socket
	}
	name := fnv1a([]byte(realPath(v.dir))) + ".qmp"
	places := []string{
		filepath.Join(os.Getenv("LOCALAPPDATA"), "reims-ctl", "run"),
		filepath.Join(os.TempDir(), "reims-ctl"),
	}
	for _, p := range places {
		if _, err := os.Lstat(filepath.Join(p, name)); err == nil {
			return filepath.Join(p, name)
		}
	}
	if own := filepath.Join(v.dir, "qmp.sock"); exists(own) {
		return own
	}
	return filepath.Join(places[0], name)
}

func exists(p string) bool { _, err := os.Lstat(p); return err == nil }

type qmp struct {
	c net.Conn
	r *bufio.Reader
}

// QEMU があいさつを返さないまま止まることがまれにある。まだ何も送っていないので、早めにあきらめてつなぎ直す
var patience = []time.Duration{1500 * time.Millisecond, 3 * time.Second, 8 * time.Second}

func (v *VM) connect() (q *qmp, err error) {
	for _, d := range patience {
		q, err = v.greet(d)
		var n net.Error
		if err == nil || !errors.As(err, &n) || !n.Timeout() {
			break
		}
	}
	return q, err
}

func (v *VM) greet(wait time.Duration) (*qmp, error) {
	c, err := net.DialTimeout("unix", v.path(), 3*time.Second)
	if err != nil {
		return nil, err
	}
	c.SetDeadline(time.Now().Add(wait))
	q := &qmp{c, bufio.NewReader(c)}
	if _, err := q.r.ReadBytes('\n'); err != nil { // あいさつ
		c.Close()
		return nil, err
	}
	if _, err := q.do("qmp_capabilities", nil); err != nil {
		c.Close()
		return nil, err
	}
	c.SetDeadline(time.Now().Add(8 * time.Second)) // ここからが本番の命令
	return q, nil
}

func (q *qmp) do(cmd string, args any) (json.RawMessage, error) {
	m := map[string]any{"execute": cmd}
	if args != nil {
		m["arguments"] = args
	}
	b, _ := json.Marshal(m)
	if _, err := q.c.Write(append(b, '\n')); err != nil {
		return nil, err
	}
	for {
		line, err := q.r.ReadBytes('\n')
		if err != nil {
			return nil, err
		}
		var a struct {
			Return json.RawMessage `json:"return"`
			Error  *struct{ Desc string }
		}
		if json.Unmarshal(line, &a) != nil {
			return nil, errors.New("QEMU の返事を読めない")
		}
		if a.Error != nil {
			return nil, qmpError{a.Error.Desc}
		}
		if a.Return != nil {
			return a.Return, nil
		}
		// それ以外は知らせ (event)。読み飛ばす
	}
}

// 1回つないで f を動かす
func (v *VM) with(f func(q *qmp) error) error {
	v.mu.Lock()
	defer v.mu.Unlock()
	q, err := v.connect()
	if err != nil {
		return err
	}
	defer q.c.Close()
	return f(q)
}

func (v *VM) target(m map[string]any) map[string]any {
	if v.device != "" {
		m["device"], m["head"] = v.device, 0
	}
	return m
}

func (v *VM) dump(file string) error {
	return v.with(func(q *qmp) error {
		// VMが一時停止中だと画面の更新を待ち続けることがあるので、先に見る
		r, err := q.do("query-status", nil)
		if err != nil {
			return err
		}
		if !strings.Contains(string(r), `"running": true`) && !strings.Contains(string(r), `"running":true`) {
			return errPaused
		}
		_, err = q.do("screendump", v.target(map[string]any{"filename": file, "format": "ppm"}))
		return err
	})
}

var errPaused = errors.New("paused")

func (v *VM) send(events []Ev) error {
	return v.with(func(q *qmp) error {
		var list []any
		for _, e := range events {
			list = append(list, e.json()...)
		}
		_, err := q.do("input-send-event", v.target(map[string]any{"events": list}))
		return err
	})
}

// 画面が2つあるVMでは、マウスを1つ目の画面へ戻す
func (v *VM) homeCursor() {
	if v.device == "" {
		return
	}
	v.with(func(q *qmp) error {
		at := func(p string) map[string]any {
			return map[string]any{"path": "/machine/peripheral/" + v.device, "property": p}
		}
		n, err := q.do("qom-get", at("displays"))
		if err != nil || string(n) == "1" {
			return err
		}
		on, err := q.do("qom-get", at("cursor-display"))
		if err != nil || string(on) == "0" {
			return err
		}
		set := at("cursor-display")
		set["value"] = 0
		_, err = q.do("qom-set", set)
		if err == nil {
			time.Sleep(300 * time.Millisecond)
		}
		return err
	})
}
