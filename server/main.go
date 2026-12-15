// Command relay matches three casual players at a time behind an HTTPS proxy.
package main

import (
	"context"
	"flag"
	"fmt"
	"log"
	"net"
	"net/http"
	"os/signal"
	"syscall"
	"time"

	"github.com/coder/websocket"
)

const playPath = "/shards/v1/play"

func writeLoop(ctx context.Context, c *websocket.Conn, p *player, stop context.CancelFunc) {
	defer stop()
	ping := time.NewTicker(15 * time.Second)
	defer ping.Stop()
	for {
		var err error
		select {
		case <-ctx.Done():
			return
		case b, ok := <-p.out:
			if !ok {
				c.Close(websocket.StatusNormalClosure, "table closed")
				return
			}
			send, done := context.WithTimeout(ctx, 4*time.Second)
			err = c.Write(send, websocket.MessageBinary, b)
			done()
		case <-ping.C:
			probe, done := context.WithTimeout(ctx, 5*time.Second)
			err = c.Ping(probe)
			done()
		}
		if err != nil {
			return
		}
	}
}

func routes(parent context.Context) http.Handler {
	mux := http.NewServeMux()
	var f floor
	slots := make(chan struct{}, 12)
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusNoContent)
	})
	mux.HandleFunc("GET "+playPath, func(w http.ResponseWriter, r *http.Request) {
		select {
		case slots <- struct{}{}:
			defer func() { <-slots }()
		default:
			http.Error(w, "busy", http.StatusServiceUnavailable)
			return
		}
		c, err := websocket.Accept(w, r, nil)
		if err != nil {
			return
		}
		defer c.CloseNow()
		c.SetReadLimit(snapshotBytes)
		ctx, stop := context.WithTimeout(parent, 30*time.Minute)
		defer stop()
		hello, done := context.WithTimeout(ctx, 5*time.Second)
		kind, b, err := c.Read(hello)
		done()
		if err != nil || kind != websocket.MessageBinary || len(b) != 4 ||
			b[0] != 'S' || b[1] != 'S' || b[2] != 10 || b[3] > 1 {
			c.Close(websocket.StatusPolicyViolation, "expected SS10 and layout")
			return
		}
		p := &player{out: make(chan []byte, 32)}
		if !f.join(p, b[3]) {
			c.Close(websocket.StatusTryAgainLater, "table busy")
			return
		}
		defer f.leave(p)
		go writeLoop(ctx, c, p, stop)
		for {
			kind, b, err := c.Read(ctx)
			if err != nil {
				return
			}
			if kind != websocket.MessageBinary || !f.forward(p, b) {
				c.Close(websocket.StatusPolicyViolation, "invalid or excessive traffic")
				return
			}
		}
	})
	return mux
}

func main() {
	addr := flag.String("listen", "127.0.0.1:17861", "private address behind the TLS proxy")
	flag.Parse()
	ln, err := net.Listen("tcp", *addr)
	if err != nil {
		log.Fatal(err)
	}
	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()
	s := &http.Server{Handler: routes(ctx), ReadHeaderTimeout: 5 * time.Second, IdleTimeout: 15 * time.Second, MaxHeaderBytes: 8192}
	go func() {
		<-ctx.Done()
		s.Close()
	}()
	fmt.Printf("Listening on %s\n", ln.Addr())
	if err := s.Serve(ln); err != http.ErrServerClosed {
		log.Fatal(err)
	}
}
