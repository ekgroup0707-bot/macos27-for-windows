package main

// VM の画面を撮って、変わったところだけを JPEG で iPad に送る。

import (
	"bytes"
	"encoding/binary"
	"errors"
	"image"
	"image/jpeg"
	"os"
	"path/filepath"
	"sync"
	"time"
)

const (
	tileW, tileH = 64, 32
	fastQuality  = 70
	fineQuality  = 92
	settle       = 350 * time.Millisecond // これだけ動かなければ、きれいに送り直す
)

type Frame struct {
	w, h int
	pix  []byte // RGB
}

func parsePPM(b []byte) (*Frame, error) {
	bad := errors.New("画面の画像を読めない")
	var n [3]int
	if len(b) < 11 || b[0] != 'P' || b[1] != '6' {
		return nil, bad
	}
	at := 2
	for i := range n {
		for at < len(b) && (b[at] == ' ' || b[at] == '\n') {
			at++
		}
		for at < len(b) && b[at] >= '0' && b[at] <= '9' && n[i] < 1<<16 {
			n[i] = n[i]*10 + int(b[at]-'0')
			at++
		}
	}
	at++
	if n[0] < 1 || n[1] < 1 || n[0] > 16384 || n[1] > 16384 || n[2] != 255 || len(b)-at < n[0]*n[1]*3 {
		return nil, bad
	}
	return &Frame{n[0], n[1], b[at : at+n[0]*n[1]*3]}, nil
}

func (f *Frame) tiles() (int, int) { return (f.w + tileW - 1) / tileW, (f.h + tileH - 1) / tileH }

// diff は a から b で変わったタイル。大きさが違えば全部
func diff(a, b *Frame) (dirty []bool, any bool) {
	cols, rows := b.tiles()
	dirty = make([]bool, cols*rows)
	if a == nil || a.w != b.w || a.h != b.h {
		for i := range dirty {
			dirty[i] = true
		}
		return dirty, true
	}
	stride := b.w * 3
	for y := 0; y < b.h; y++ {
		ra, rb := a.pix[y*stride:(y+1)*stride], b.pix[y*stride:(y+1)*stride]
		if bytes.Equal(ra, rb) {
			continue
		}
		any = true
		row := dirty[y/tileH*cols : (y/tileH+1)*cols]
		for c := range row {
			if !row[c] {
				lo, hi := c*tileW*3, min((c+1)*tileW*3, stride)
				row[c] = !bytes.Equal(ra[lo:hi], rb[lo:hi])
			}
		}
	}
	return dirty, any
}

// rects は印のついたタイルを四角にまとめる。1つの高さは encode を分けられるように 128 まで
func rects(dirty []bool, f *Frame) []image.Rectangle {
	cols, rows := f.tiles()
	left := append([]bool(nil), dirty...)
	var out []image.Rectangle
	for r := 0; r < rows; r++ {
		for c := 0; c < cols; c++ {
			if !left[r*cols+c] {
				continue
			}
			e := c
			for e < cols && left[r*cols+e] {
				e++
			}
			b := r + 1
		grow:
			for ; b < rows && b-r < 128/tileH; b++ {
				for i := c; i < e; i++ {
					if !left[b*cols+i] {
						break grow
					}
				}
			}
			for y := r; y < b; y++ {
				for i := c; i < e; i++ {
					left[y*cols+i] = false
				}
			}
			out = append(out, image.Rect(c*tileW, r*tileH, min(e*tileW, f.w), min(b*tileH, f.h)))
		}
	}
	return out
}

func encodeRect(f *Frame, r image.Rectangle, quality int) []byte {
	w, h := r.Dx(), r.Dy()
	img := image.NewRGBA(image.Rect(0, 0, w, h))
	for y := 0; y < h; y++ {
		src := f.pix[((r.Min.Y+y)*f.w+r.Min.X)*3:][:w*3]
		dst := img.Pix[y*img.Stride:][:w*4]
		for i, j := 0, 0; i < len(src); i, j = i+3, j+4 {
			dst[j], dst[j+1], dst[j+2], dst[j+3] = src[i], src[i+1], src[i+2], 255
		}
	}
	var b bytes.Buffer
	jpeg.Encode(&b, img, &jpeg.Options{Quality: quality})
	return b.Bytes()
}

// 同時に2つまで。VM の CPU を取りすぎない
var encoders = make(chan struct{}, 2)

// message: 1, 番号(4), 幅(2), 高さ(2), 数(2), それぞれ x y w h (2ずつ) 長さ(4) JPEG
func message(f *Frame, dirty []bool, quality int, seq uint32) []byte {
	rs := rects(dirty, f)
	jpegs := make([][]byte, len(rs))
	var wg sync.WaitGroup
	for i := range rs {
		wg.Add(1)
		encoders <- struct{}{}
		go func() {
			defer func() { <-encoders; wg.Done() }()
			jpegs[i] = encodeRect(f, rs[i], quality)
		}()
	}
	wg.Wait()
	le := binary.LittleEndian
	b := le.AppendUint32([]byte{1}, seq)
	for _, n := range []int{f.w, f.h, len(rs)} {
		b = le.AppendUint16(b, uint16(n))
	}
	for i, r := range rs {
		for _, n := range []int{r.Min.X, r.Min.Y, r.Dx(), r.Dy()} {
			b = le.AppendUint16(b, uint16(n))
		}
		b = le.AppendUint32(b, uint32(len(jpegs[i])))
		b = append(b, jpegs[i]...)
	}
	return b
}

// Screen は見ている iPad がいる間だけ画面を撮る
type Screen struct {
	vm    *VM
	input *Input
	dir   string
	fps   int

	mu      sync.Mutex
	viewers map[*Viewer]bool
	frame   *Frame
	state   string // running, paused, off
	kick    chan struct{}
}

type Viewer struct {
	dirty, rough []bool // まだ送っていないところ、粗く送ったところ
	changed      time.Time
	wake         chan struct{}
}

func newScreen(vm *VM, in *Input, dir string, fps int) *Screen {
	return &Screen{vm: vm, input: in, dir: dir, fps: fps, viewers: map[*Viewer]bool{}, state: "off", kick: make(chan struct{}, 1)}
}

func nudge(c chan struct{}) {
	select {
	case c <- struct{}{}:
	default:
	}
}

func (s *Screen) join() *Viewer {
	v := &Viewer{wake: make(chan struct{}, 1)}
	s.mu.Lock()
	defer s.mu.Unlock()
	s.viewers[v] = true
	if s.frame != nil {
		v.dirty, _ = diff(nil, s.frame)
	}
	nudge(s.kick)
	return v
}

func (s *Screen) leave(v *Viewer) {
	s.mu.Lock()
	defer s.mu.Unlock()
	delete(s.viewers, v)
}

func (s *Screen) count() int { s.mu.Lock(); defer s.mu.Unlock(); return len(s.viewers) }

func (s *Screen) now() string { s.mu.Lock(); defer s.mu.Unlock(); return s.state }

func (s *Screen) set(state string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.state != state {
		s.state = state
		for v := range s.viewers {
			nudge(v.wake)
		}
	}
}

func (s *Screen) put(f *Frame) (changed bool) {
	s.mu.Lock()
	defer s.mu.Unlock()
	d, any := diff(s.frame, f)
	resized := s.frame == nil || s.frame.w != f.w || s.frame.h != f.h
	s.frame, s.state = f, "running"
	if !any {
		return false
	}
	for v := range s.viewers {
		if resized || len(v.dirty) != len(d) {
			v.dirty, _ = diff(nil, f)
			v.rough = nil
		} else {
			for i, x := range d {
				v.dirty[i] = v.dirty[i] || x
			}
		}
		v.changed = time.Now()
		nudge(v.wake)
	}
	return true
}

// next は v に送る分を取り出す。無ければ、あとどれだけ待てば仕上げを送れるか (0 は用なし)
func (s *Screen) next(v *Viewer) (f *Frame, tiles []bool, quality int, wait time.Duration) {
	s.mu.Lock()
	defer s.mu.Unlock()
	f = s.frame
	if f == nil {
		return nil, nil, 0, 0
	}
	has := func(b []bool) bool { return bytes.IndexByte(asBytes(b), 1) >= 0 }
	if has(v.dirty) {
		tiles = v.dirty
		if len(v.rough) != len(tiles) {
			v.rough = make([]bool, len(tiles))
		}
		n := 0
		for i, x := range tiles {
			v.rough[i] = v.rough[i] || x
			if x {
				n++
			}
		}
		v.dirty = make([]bool, len(tiles))
		// 文字を打ったときなど小さい変化は、最初からきれいに送る
		if n*20 <= len(tiles) {
			for i, x := range tiles {
				v.rough[i] = v.rough[i] && !x
			}
			return f, tiles, fineQuality, 0
		}
		return f, tiles, fastQuality, 0
	}
	if has(v.rough) {
		if left := settle - time.Since(v.changed); left > 0 {
			return nil, nil, 0, left
		}
		tiles, v.rough = v.rough, nil
		return f, tiles, fineQuality, 0
	}
	return nil, nil, 0, 0
}

func asBytes(b []bool) []byte {
	out := make([]byte, len(b))
	for i, x := range b {
		if x {
			out[i] = 1
		}
	}
	return out
}

func (s *Screen) grab() (*Frame, error) {
	file := filepath.Join(s.dir, "frame.ppm")
	defer os.Remove(file) // すぐ消す。残すと Windows がディスクに書いてしまう
	if err := s.vm.dump(file); err != nil {
		return nil, err
	}
	b, err := os.ReadFile(file)
	if err != nil {
		return nil, err
	}
	return parsePPM(b)
}

func (s *Screen) run() {
	still := 0
	for {
		if s.count() == 0 {
			select { // 誰も見ていない間は、VM が動いているかだけをたまに見る
			case <-s.kick:
			case <-time.After(20 * time.Second):
				s.probe()
			}
			continue
		}
		began := time.Now()
		f, err := s.grab()
		if err != nil {
			if err == errPaused {
				s.set("paused")
			} else {
				s.set("off")
			}
			still = 0
			time.Sleep(time.Second)
			continue
		}
		took := time.Since(began)
		if s.put(f) {
			still = 0
		} else {
			still++
		}
		every := max(time.Second/time.Duration(s.fps), 3*took)
		if still >= 5 && s.input.idle() > 2*time.Second {
			every = 250 * time.Millisecond
		}
		select {
		case <-s.kick:
			// 操作した直後は早めに撮る。ただし VM を止め続けない
			time.Sleep(max(0, 2*took-time.Since(began)))
		case <-time.After(every - time.Since(began)):
		}
	}
}

func (s *Screen) probe() {
	err := s.vm.with(func(q *qmp) error { return nil })
	if err != nil {
		s.set("off")
	} else {
		s.set("running")
	}
}
