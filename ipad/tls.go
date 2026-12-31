package main

// iPad アプリとの通信の暗号化。証明書は自分で作り、その指紋を QR コードに入れて渡す。
// 同じポートで、最初の1バイトが TLS (0x16) なら暗号化、違えばブラウザ用の普通の HTTP として扱う。

import (
	"bufio"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/sha256"
	"crypto/tls"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/hex"
	"encoding/pem"
	"math/big"
	"net"
	"os"
	"time"
)

func loadCert(file string) (tls.Certificate, string, error) {
	c, err := tls.LoadX509KeyPair(file, file)
	if err != nil {
		key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
		if err != nil {
			return c, "", err
		}
		t := &x509.Certificate{
			SerialNumber: big.NewInt(time.Now().UnixNano()),
			Subject:      pkix.Name{CommonName: "macos27-ipad"},
			DNSNames:     []string{"macos27-ipad"},
			NotBefore:    time.Now().Add(-48 * time.Hour),
			NotAfter:     time.Now().AddDate(30, 0, 0),
			KeyUsage:     x509.KeyUsageDigitalSignature,
			ExtKeyUsage:  []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth},
		}
		der, err := x509.CreateCertificate(rand.Reader, t, t, &key.PublicKey, key)
		if err != nil {
			return c, "", err
		}
		k, err := x509.MarshalPKCS8PrivateKey(key)
		if err != nil {
			return c, "", err
		}
		out := append(pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: der}), pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: k})...)
		if err := os.WriteFile(file, out, 0o600); err != nil {
			return c, "", err
		}
		if c, err = tls.LoadX509KeyPair(file, file); err != nil {
			return c, "", err
		}
	}
	sum := sha256.Sum256(c.Certificate[0])
	return c, hex.EncodeToString(sum[:]), nil
}

type peeked struct {
	net.Conn
	r *bufio.Reader
}

func (p peeked) Read(b []byte) (int, error) { return p.r.Read(b) }

// either は1つのポートで両方を受ける
type either struct {
	net.Listener
	conf  *tls.Config
	ready chan net.Conn
}

func newEither(l net.Listener, c tls.Certificate) *either {
	e := &either{l, &tls.Config{Certificates: []tls.Certificate{c}, MinVersion: tls.VersionTLS13, NextProtos: []string{"http/1.1"}}, make(chan net.Conn)}
	go func() {
		for {
			c, err := l.Accept()
			if err != nil {
				close(e.ready)
				return
			}
			go func() {
				c.SetReadDeadline(time.Now().Add(10 * time.Second))
				r := bufio.NewReader(c)
				b, err := r.Peek(1)
				if err != nil {
					c.Close()
					return
				}
				c.SetReadDeadline(time.Time{})
				if p := (peeked{c, r}); b[0] == 0x16 {
					e.ready <- tls.Server(p, e.conf)
				} else {
					e.ready <- p
				}
			}()
		}
	}()
	return e
}

func (e *either) Accept() (net.Conn, error) {
	c, ok := <-e.ready
	if !ok {
		return nil, net.ErrClosed
	}
	return c, nil
}
