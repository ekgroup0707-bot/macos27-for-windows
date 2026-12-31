package main

import (
	"crypto/tls"
	"fmt"
	"io"
	"math/rand"
	"net"
	"net/http"
	"testing"
)

func noisy(w, h int) *Frame {
	f := &Frame{w, h, make([]byte, w*h*3)}
	for i := range f.pix {
		f.pix[i] = byte(i/300) ^ byte(rand.Intn(24))
	}
	return f
}

// 画面全体が変わったときの、送る準備の時間
func BenchmarkWhole(b *testing.B) {
	f := noisy(1280, 720)
	d, _ := diff(nil, f)
	for b.Loop() {
		message(f, d, fastQuality, 1)
	}
}

func BenchmarkStill(b *testing.B) {
	f, g := noisy(1280, 720), noisy(1280, 720)
	copy(g.pix, f.pix)
	for b.Loop() {
		diff(f, g)
	}
}

func TestHash(t *testing.T) { // FNV-1a の決まった値
	if fnv1a([]byte("a")) != "af63dc4c8601ec8c" {
		t.Fatal(fnv1a([]byte("a")))
	}
}

func TestRects(t *testing.T) { // まとめた四角が、印のところをちょうど1回ずつ覆う
	for range 200 {
		f := &Frame{1 + rand.Intn(900), 1 + rand.Intn(700), nil}
		c, r := f.tiles()
		d := make([]bool, c*r)
		for i := range d {
			d[i] = rand.Intn(3) > 0
		}
		n := make([]int, c*r)
		for _, q := range rects(d, f) {
			if q.Max.X > f.w || q.Max.Y > f.h || q.Empty() {
				t.Fatal(q)
			}
			for y := q.Min.Y; y < q.Max.Y; y += tileH {
				for x := q.Min.X; x < q.Max.X; x += tileW {
					n[y/tileH*c+x/tileW]++
				}
			}
		}
		for i := range d {
			if (n[i] == 1) != d[i] || n[i] > 1 {
				t.Fatal("ずれ")
			}
		}
	}
}

func TestPPM(t *testing.T) {
	if f, err := parsePPM([]byte("P6\n2 1\n255\n\xff\x00\x00\x00\x00\xff")); err != nil || f.w != 2 || f.pix[5] != 255 {
		t.Fatal(err)
	}
	for _, s := range []string{"", "P6\n2 1\n255\nabc", "P6\n99999 99999\n255\n", "P5\n1 1\n255\nabc"} {
		if _, err := parsePPM([]byte(s)); err == nil {
			t.Fatal(s)
		}
	}
}

func TestEither(t *testing.T) { // 同じポートで、暗号化ありとなしの両方に答える。証明書は使い回す
	file := t.TempDir() + "/cert.pem"
	c, print, err := loadCert(file)
	if _, again, _ := loadCert(file); err != nil || again != print || len(print) != 64 {
		t.Fatal(err, print, again)
	}
	l, _ := net.Listen("tcp", "127.0.0.1:0")
	go http.Serve(newEither(l, c), http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { fmt.Fprint(w, r.TLS != nil) }))
	quiet, _ := net.Dial("tcp", l.Addr().String()) // 黙っている相手がいても、他は待たされない
	defer quiet.Close()
	h := http.Client{Transport: &http.Transport{TLSClientConfig: &tls.Config{InsecureSkipVerify: true}}}
	for _, u := range []string{"http", "https"} {
		r, err := h.Get(u + "://" + l.Addr().String())
		if err != nil {
			t.Fatal(err)
		}
		if b, _ := io.ReadAll(r.Body); string(b) != fmt.Sprint(u == "https") {
			t.Fatal(u, string(b))
		}
	}
}
