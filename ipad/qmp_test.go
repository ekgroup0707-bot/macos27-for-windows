package main

import (
	"bufio"
	"fmt"
	"net"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

// あいさつを返さない相手に当たっても、つなぎ直して、操作を1回だけ届ける
func TestReconnect(t *testing.T) {
	old := patience
	patience = []time.Duration{100 * time.Millisecond, 100 * time.Millisecond, time.Second}
	defer func() { patience = old }()
	p := filepath.Join(t.TempDir(), "q")
	l, err := net.Listen("unix", p)
	if err != nil {
		t.Fatal(err)
	}
	defer l.Close()
	got := make(chan string, 9)
	go func() {
		for i := 0; ; i++ {
			c, err := l.Accept()
			if err != nil {
				return
			}
			if i < 2 {
				continue // 黙ったまま
			}
			fmt.Fprintln(c, `{"QMP":{}}`)
			for r := bufio.NewScanner(c); r.Scan(); fmt.Fprintln(c, `{"return":{}}`) {
				if strings.Contains(r.Text(), "input-send-event") {
					got <- r.Text()
				}
			}
		}
	}()
	if err := (&VM{socket: p}).send([]Ev{key("a", true)}); err != nil {
		t.Fatal(err)
	}
	if len(got) != 1 {
		t.Fatalf("%d 回届いた", len(got))
	}
}
