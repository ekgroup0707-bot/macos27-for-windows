// macos27-ipad: iPad のブラウザから macOS 27 の VM を見て操作するための、Windows 側のアプリ
package main

import (
	"context"
	"crypto/rand"
	"crypto/subtle"
	_ "embed"
	"encoding/hex"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"html"
	"io"
	"log"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"github.com/coder/websocket"
	"rsc.io/qr"
)

//go:embed web/app.html
var appPage string

//go:embed web/pc.html
var pcPage string

//go:embed web/icon.png
var icon []byte

//go:embed web/mac.sh
var macScript string

type State struct{ IPad, Mac string } // 鍵。URL に入る

type Server struct {
	port   int
	file   string
	print  string // 証明書の指紋
	screen *Screen
	input  *Input

	mu      sync.Mutex
	state   State
	clients map[*client]bool
	macSeen time.Time
	macWant []macJob
	macWake chan struct{}
}

type client struct {
	say  chan any
	stop context.CancelFunc
}

type macJob struct{ do, text string }

func newKey() string {
	b := make([]byte, 16)
	rand.Read(b)
	return hex.EncodeToString(b)
}

func (s *Server) load() error {
	b, err := os.ReadFile(s.file)
	if err == nil && json.Unmarshal(b, &s.state) == nil && len(s.state.IPad) == 32 && len(s.state.Mac) == 32 {
		return nil
	}
	s.state = State{newKey(), newKey()}
	return s.save()
}

func (s *Server) save() error {
	b, _ := json.Marshal(s.state)
	return os.WriteFile(s.file, b, 0o600)
}

func same(a, b string) bool { return subtle.ConstantTimeCompare([]byte(a), []byte(b)) == 1 }

func (s *Server) keys() State { s.mu.Lock(); defer s.mu.Unlock(); return s.state }

// iPad 用のページとソケットは、正しい鍵がないと何も返さない
func (s *Server) ipad(f http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if !same(r.URL.Query().Get("k"), s.keys().IPad) {
			w.Header().Set("Content-Type", "text/html; charset=utf-8")
			w.WriteHeader(http.StatusForbidden)
			io.WriteString(w, `<!doctype html><meta name=viewport content="width=device-width"><body style="font:18px sans-serif;padding:2em">リンクが古いか、間違ってる。PC の画面の QR コードをもう一度読み取って。`)
			return
		}
		f(w, r)
	}
}

// PC 用のページは、この PC のブラウザからだけ開ける
func (s *Server) pc(f http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		ip, _, _ := net.SplitHostPort(r.RemoteAddr)
		local := net.ParseIP(ip) != nil && net.ParseIP(ip).IsLoopback()
		if !local || r.Host != fmt.Sprintf("127.0.0.1:%d", s.port) || (r.Method != "GET" && r.Header.Get("X-PC") != "1") {
			http.Error(w, "この PC からだけ開ける", http.StatusForbidden)
			return
		}
		f(w, r)
	}
}

func (s *Server) mac(f http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if !same(r.PathValue("key"), s.keys().Mac) {
			http.NotFound(w, r)
			return
		}
		f(w, r)
	}
}

func (s *Server) routes() http.Handler {
	m := http.NewServeMux()
	page := func(w http.ResponseWriter, kind, body string) {
		w.Header().Set("Content-Type", kind)
		w.Header().Set("Cache-Control", "no-store")
		w.Header().Set("Referrer-Policy", "no-referrer")
		w.Header().Set("X-Frame-Options", "DENY")
		io.WriteString(w, body)
	}
	m.HandleFunc("GET /{$}", s.ipad(func(w http.ResponseWriter, r *http.Request) {
		page(w, "text/html; charset=utf-8", strings.NewReplacer("{{KEY}}", s.keys().IPad, "{{HOST}}", mdnsName(), "{{PORT}}", fmt.Sprint(s.port)).Replace(appPage))
	}))
	m.HandleFunc("GET /app.webmanifest", s.ipad(func(w http.ResponseWriter, r *http.Request) {
		b, _ := json.Marshal(map[string]any{
			"name": "macOS 27", "short_name": "macOS 27", "display": "standalone", "start_url": "/?k=" + s.keys().IPad, "scope": "/",
			"background_color": "#000000", "theme_color": "#000000",
			"icons": []any{map[string]string{"src": "/icon.png", "sizes": "512x512", "type": "image/png"}},
		})
		page(w, "application/manifest+json", string(b))
	}))
	m.HandleFunc("GET /icon.png", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "image/png")
		w.Write(icon)
	})
	m.HandleFunc("GET /ping", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Access-Control-Allow-Origin", "*")
		io.WriteString(w, "macos27-ipad")
	})
	m.HandleFunc("GET /ws", s.ipad(s.socket))

	m.HandleFunc("GET /pc", s.pc(func(w http.ResponseWriter, r *http.Request) { page(w, "text/html; charset=utf-8", pcPage) }))
	m.HandleFunc("GET /pc/state", s.pc(func(w http.ResponseWriter, r *http.Request) {
		s.mu.Lock()
		n, mac := len(s.clients), s.macHere()
		s.mu.Unlock()
		var links []string
		for _, ip := range addresses() {
			// # の後ろは iPad アプリだけが使う: 証明書の指紋と、アドレスが変わったときのための名前
			links = append(links, fmt.Sprintf("http://%s:%d/?k=%s#f=%s&h=%s", ip, s.port, s.keys().IPad, s.print, mdnsName()))
		}
		b, _ := json.Marshal(map[string]any{"links": links, "vm": s.screen.now(), "ipads": n, "mac": mac})
		page(w, "application/json", string(b))
	}))
	m.HandleFunc("GET /pc/qr", s.pc(func(w http.ResponseWriter, r *http.Request) {
		c, err := qr.Encode(r.URL.Query().Get("u"), qr.M)
		if err != nil {
			http.Error(w, err.Error(), 400)
			return
		}
		c.Scale = 8
		page(w, "image/png", string(c.PNG()))
	}))
	m.HandleFunc("POST /pc/new", s.pc(func(w http.ResponseWriter, r *http.Request) {
		s.mu.Lock()
		s.state.IPad = newKey()
		err := s.save()
		for c := range s.clients {
			c.stop()
		}
		s.mu.Unlock()
		if err != nil {
			http.Error(w, err.Error(), 500)
		}
	}))
	m.HandleFunc("POST /pc/quit", s.pc(func(w http.ResponseWriter, r *http.Request) {
		s.input.release()
		time.AfterFunc(500*time.Millisecond, func() { os.Exit(0) })
	}))

	// macOS の中の補助
	m.HandleFunc("GET /m/{key}", s.mac(func(w http.ResponseWriter, r *http.Request) {
		hosts := []string{}
		for _, ip := range addresses() {
			hosts = append(hosts, fmt.Sprintf("%s:%d", ip, s.port))
		}
		// 10.0.2.2 は VM から見たこの PC。PC のアドレスが変わったときの予備
		hosts = append(hosts, fmt.Sprintf("10.0.2.2:%d", s.port))
		page(w, "text/plain; charset=utf-8", strings.NewReplacer("{{HOSTS}}", strings.Join(hosts, " "), "{{KEY}}", s.keys().Mac).Replace(macScript))
	}))
	m.HandleFunc("GET /m/{key}/next", s.mac(s.macNext))
	m.HandleFunc("POST /m/{key}/clip", s.mac(func(w http.ResponseWriter, r *http.Request) {
		b, err := io.ReadAll(http.MaxBytesReader(w, r.Body, 1<<20))
		if err != nil {
			s.tell(map[string]any{"t": "toast", "s": "コピーした文字が大きすぎる (1MBまで)"})
			return
		}
		s.tell(map[string]any{"t": "clip", "s": string(b)})
	}))
	m.HandleFunc("POST /m/{key}/pasted", s.mac(func(w http.ResponseWriter, r *http.Request) {
		s.input.add(tap("v", "meta_l")...)
	}))
	return m
}

const macPoll = 20 * time.Second

func (s *Server) macHere() bool { return time.Since(s.macSeen) < macPoll+15*time.Second }

func (s *Server) macNext(w http.ResponseWriter, r *http.Request) {
	end := time.After(macPoll)
	s.mu.Lock()
	was := s.macHere()
	s.macSeen = time.Now()
	s.mu.Unlock()
	if !was {
		s.tell(map[string]any{"t": "mac", "on": true})
	}
	for {
		s.mu.Lock()
		if len(s.macWant) > 0 {
			j := s.macWant[0]
			s.macWant = s.macWant[1:]
			s.mu.Unlock()
			w.Header().Set("X-Do", j.do)
			io.WriteString(w, j.text)
			return
		}
		s.mu.Unlock()
		select {
		case <-s.macWake:
		case <-end:
			w.Header().Set("X-Do", "none")
			return
		case <-r.Context().Done():
			return
		}
	}
}

func (s *Server) askMac(do, text string) bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	if !s.macHere() {
		return false
	}
	if len(s.macWant) > 50 {
		s.macWant = s.macWant[1:]
	}
	s.macWant = append(s.macWant, macJob{do, text})
	nudge(s.macWake)
	return true
}

func (s *Server) tell(m any) {
	s.mu.Lock()
	defer s.mu.Unlock()
	for c := range s.clients {
		select {
		case c.say <- m:
		default:
		}
	}
}

type order struct {
	T    string
	X, Y float64
	B, K string
	D    bool
	N    int
	S    string
	Seq  uint32
	Mods []string
}

func spot(o order) Ev {
	f := func(v float64) int { return int(min(1, max(0, v)) * 0x7fff) }
	return Ev{kind: "abs", x: f(o.X), y: f(o.Y)}
}

func (s *Server) socket(w http.ResponseWriter, r *http.Request) {
	conn, err := websocket.Accept(w, r, &websocket.AcceptOptions{CompressionMode: websocket.CompressionDisabled})
	if err != nil {
		return
	}
	defer conn.CloseNow()
	conn.SetReadLimit(2 << 20)
	ctx, stop := context.WithCancel(context.Background())
	defer stop()
	c := &client{say: make(chan any, 32), stop: stop}
	s.mu.Lock()
	s.clients[c] = true
	mac := s.macHere()
	s.mu.Unlock()
	view := s.screen.join()
	defer func() {
		s.screen.leave(view)
		s.mu.Lock()
		delete(s.clients, c)
		s.mu.Unlock()
		s.input.release()
	}()

	acks := make(chan uint32, 8)
	c.say <- map[string]any{"t": "mac", "on": mac}
	go func() { defer stop(); s.push(ctx, conn, c, view, acks) }()

	for {
		kind, b, err := conn.Read(ctx)
		if err != nil {
			return
		}
		var o order
		if kind != websocket.MessageText || json.Unmarshal(b, &o) != nil {
			continue
		}
		if o.T == "ack" {
			select {
			case acks <- o.Seq:
			case <-ctx.Done():
				return
			}
			continue
		}
		s.obey(c, o)
	}
}

// push は画面と知らせを送る。返事の来ていない画面が2枚あれば、次は待つ
func (s *Server) push(ctx context.Context, conn *websocket.Conn, c *client, v *Viewer, acks chan uint32) {
	write := func(kind websocket.MessageType, b []byte) error {
		ctx, done := context.WithTimeout(ctx, 15*time.Second)
		defer done()
		return conn.Write(ctx, kind, b)
	}
	var seq, acked uint32
	told := ""
	alive := time.NewTicker(5 * time.Second)
	defer alive.Stop()
	for {
		if now := s.screen.now(); now != told {
			told = now
			b, _ := json.Marshal(map[string]any{"t": "vm", "s": now})
			if write(websocket.MessageText, b) != nil {
				return
			}
		}
		var later <-chan time.Time
		wake := v.wake
		if seq-acked < 2 {
			f, tiles, quality, wait := s.screen.next(v)
			if tiles != nil {
				seq++
				if write(websocket.MessageBinary, message(f, tiles, quality, seq)) != nil {
					return
				}
				continue
			}
			if wait > 0 {
				later = time.After(wait)
			}
		}
		select {
		case <-ctx.Done():
			return
		case n := <-acks:
			if n <= seq && n > acked {
				acked = n
			}
		case m := <-c.say:
			b, _ := json.Marshal(m)
			if write(websocket.MessageText, b) != nil {
				return
			}
		case <-wake:
		case <-later:
		case <-alive.C:
			if write(websocket.MessageText, []byte(`{"t":"alive"}`)) != nil {
				return
			}
		}
	}
}

var buttons = map[string]bool{"left": true, "right": true, "middle": true}

func (s *Server) obey(c *client, o order) {
	in := s.input
	say := func(m map[string]any) {
		select {
		case c.say <- m:
		default:
		}
	}
	switch o.T {
	case "m":
		in.add([]Ev{spot(o)})
	case "b":
		if buttons[o.B] {
			// 位置とボタンを同じ1回で送ると、狙ったところで押される
			in.add([]Ev{spot(o), {kind: "btn", name: o.B, down: o.D}})
		}
	case "w":
		name := "wheel-up"
		if o.N < 0 {
			name, o.N = "wheel-down", -o.N
		}
		in.add([]Ev{spot(o)})
		for range min(o.N, 20) {
			in.add([]Ev{{kind: "btn", name: name, down: true}, {kind: "btn", name: name}})
		}
	case "k":
		if qcodes[o.K] {
			in.add([]Ev{key(o.K, o.D)})
		}
	case "tap":
		for _, m := range o.Mods {
			if !qcodes[m] {
				return
			}
		}
		if qcodes[o.K] {
			in.add(tap(o.K, o.Mods...)...)
		}
	case "up":
		in.release()
	case "text":
		if groups, ok := typed(o.S); ok && len(groups) <= 2000 {
			in.add(groups...)
		} else if !s.askMac("paste", o.S) {
			say(map[string]any{"t": "needmac"})
		}
	case "copy": // macOS で選んだ文字を iPad へ
		s.mu.Lock()
		here := s.macHere()
		s.mu.Unlock()
		if !here {
			say(map[string]any{"t": "needmac"})
			return
		}
		in.add(tap("c", "meta_l")...)
		time.AfterFunc(700*time.Millisecond, func() { s.askMac("send", "") })
	case "terminal": // 補助を入れる 1つ目
		in.add(tap("lang2")...)
		in.add(tap("spc", "meta_l")...)
		time.AfterFunc(2500*time.Millisecond, func() {
			g, _ := typed("terminal")
			in.add(g...)
			time.AfterFunc(2500*time.Millisecond, func() { in.add(tap("ret")...) })
		})
	case "macline": // 画面にも出す
		say(map[string]any{"t": "macline", "s": s.macLine()})
	case "macinstall": // 2つ目
		g, _ := typed(s.macLine() + "\n")
		in.add(tap("lang2")...)
		in.add(g...)
	}
}

func (s *Server) macLine() string {
	host := "10.0.2.2"
	if a := addresses(); len(a) > 0 {
		host = a[0]
	}
	return fmt.Sprintf("curl -fsS http://%s:%d/m/%s | sh", host, s.port, s.keys().Mac)
}

func mdnsName() string {
	n, _ := os.Hostname()
	n = strings.ToLower(n)
	for _, c := range n {
		if !(c >= 'a' && c <= 'z' || c >= '0' && c <= '9' || c == '-') {
			return ""
		}
	}
	if n == "" {
		return ""
	}
	return html.EscapeString(n) + ".local"
}

// addresses は iPad から見えそうな、この PC の IPv4。いつも使う回線のものが先
func addresses() []string {
	var out []string
	add := func(ip net.IP) {
		if ip = ip.To4(); ip == nil || !(ip.IsPrivate() || ip[0] == 100 && ip[1]&0xc0 == 64) { // 100.64/10 は Tailscale など
			return
		}
		for _, o := range out {
			if o == ip.String() {
				return
			}
		}
		out = append(out, ip.String())
	}
	// UDP の「接続」は何も送らず、使う回線だけがわかる
	if c, err := net.Dial("udp4", "192.0.2.1:9"); err == nil {
		add(c.LocalAddr().(*net.UDPAddr).IP)
		c.Close()
	}
	list, _ := net.Interfaces()
	for _, i := range list {
		n := strings.ToLower(i.Name)
		if i.Flags&net.FlagUp == 0 || i.Flags&net.FlagLoopback != 0 || strings.Contains(n, "vethernet") || strings.Contains(n, "virtualbox") || strings.Contains(n, "vmware") {
			continue
		}
		as, _ := i.Addrs()
		for _, a := range as {
			if n, ok := a.(*net.IPNet); ok {
				add(n.IP)
			}
		}
	}
	return out
}

func main() {
	home := filepath.Join(os.Getenv("LOCALAPPDATA"), "macos27", "ipad")
	vmdir := flag.String("vm", "", "VM のフォルダ")
	socket := flag.String("qmp", "", "QMP ソケット (テスト用)")
	device := flag.String("device", "gfx", "画面の機器 (空なら最初の画面)")
	dir := flag.String("dir", home, "設定と記録の置き場所")
	port := flag.Int("port", 27027, "ポート")
	fps := flag.Int("fps", 20, "1秒に撮る回数の上限")
	open := flag.Bool("open", false, "この PC のブラウザで QR コードを開く")
	flag.Parse()
	page := fmt.Sprintf("http://127.0.0.1:%d/pc", *port)

	fail := func(err error) {
		log.Print(err)
		tellError(err.Error())
		os.Exit(1)
	}
	if err := os.MkdirAll(*dir, 0o700); err != nil {
		fail(err)
	}
	l, err := net.Listen("tcp4", fmt.Sprintf(":%d", *port))
	if err != nil {
		// もう動いているなら、そのページを開くだけ
		c := http.Client{Timeout: 2 * time.Second}
		if r, e := c.Get(fmt.Sprintf("http://127.0.0.1:%d/ping", *port)); e == nil {
			b, _ := io.ReadAll(io.LimitReader(r.Body, 100))
			r.Body.Close()
			if string(b) == "macos27-ipad" {
				if *open {
					openURL(page)
				}
				return
			}
		}
		fail(errors.New("ポートを開けない: " + err.Error()))
	}
	if f, err := os.Create(filepath.Join(*dir, "ipad.log")); err == nil {
		log.SetOutput(f)
	}
	vm := &VM{dir: *vmdir, socket: *socket, device: *device}
	log.Printf("始めた。ポート %d、VM のソケット %s", *port, vm.path())
	in := newInput(vm)
	sc := newScreen(vm, in, *dir, max(1, min(60, *fps)))
	in.drop = func() { nudge(sc.kick) }
	s := &Server{port: *port, file: filepath.Join(*dir, "state.json"), screen: sc, input: in, clients: map[*client]bool{}, macWake: make(chan struct{}, 1)}
	if err := s.load(); err != nil {
		fail(err)
	}
	cert, print, err := loadCert(filepath.Join(*dir, "cert.pem"))
	if err != nil {
		fail(err)
	}
	s.print = print
	go in.run()
	go sc.run()
	go s.leaveWhenIdle(30 * time.Minute)
	if *open {
		openURL(page)
	}
	srv := &http.Server{Handler: s.routes(), ReadHeaderTimeout: 10 * time.Second}
	fail(srv.Serve(newEither(l, cert)))
}

// VM も iPad もしばらく居なければ、自分で終わる
func (s *Server) leaveWhenIdle(limit time.Duration) {
	last := time.Now()
	for range time.Tick(time.Minute) {
		if s.screen.count() > 0 || s.screen.now() != "off" {
			last = time.Now()
		}
		if time.Since(last) > limit {
			log.Print("VM も iPad も居ないので終わる")
			os.Exit(0)
		}
	}
}
