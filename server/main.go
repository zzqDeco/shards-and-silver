// Command relay serves the tables behind an HTTPS proxy.
package main

import (
	"context"
	"flag"
	"fmt"
	"log"
	"net"
	"net/http"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"syscall"
	"time"

	"github.com/coder/websocket"
)

const playPath = "/shards/v1/play"
const rankedPath = "/shards/v1/ranked"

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
	return tableRoutes(parent, &floor{}, nil)
}

func tableRoutes(parent context.Context, f *floor, l *league) http.Handler {
	mux := http.NewServeMux()
	slots := make(chan struct{}, 12)
	var local *house
	if l != nil {
		local, _ = l.accounts.(*house)
		if local != nil {
			mux.HandleFunc("POST "+accountPath+"{action}", func(w http.ResponseWriter, r *http.Request) { local.account(w, r, l) })
		}
	}
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, r *http.Request) {
		if l != nil {
			l.book.mu.Lock()
			failed := l.book.failed != nil
			l.book.mu.Unlock()
			if failed {
				w.WriteHeader(503)
				return
			}
		}
		w.WriteHeader(http.StatusNoContent)
	})
	serve := func(w http.ResponseWriter, r *http.Request) {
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
		if err != nil || kind != websocket.MessageBinary || len(b) < 4 ||
			b[0] != 'S' || b[2] != protocolVersion || b[3] > 1 ||
			!(len(b) == 4 && (b[1] == 'S' || b[1] == 'P') || len(b) == 12 && (b[1] == 'R' || b[1] == 'U' || b[1] == 'G')) {
			c.Close(websocket.StatusPolicyViolation, fmt.Sprintf("expected protocol %d and layout", protocolVersion))
			return
		}
		// The production casual proxy intentionally strips Authorization.
		// Keep game sessions and the player store on a separate path.
		if (r.URL.Path == rankedPath && b[1] == 'S') || (local != nil && r.URL.Path == playPath && b[1] != 'S') {
			c.Close(websocket.StatusPolicyViolation, "wrong table path")
			return
		}
		p := &player{detailed: r.Header.Get("X-Shards-Results") == "2", out: make(chan []byte, 32), stop: stop}
		forward := f.forward
		if b[1] == 'S' {
			if !f.join(p, b[3]) {
				c.Close(websocket.StatusTryAgainLater, "table busy")
				return
			}
			defer f.leave(p)
		} else {
			reply, joined := l.handle(ctx, r, p, b)
			if !joined {
				if reply == nil {
					reply = []byte{'X'}
				}
				c.Write(ctx, websocket.MessageBinary, reply)
				c.Close(websocket.StatusNormalClosure, "request completed")
				return
			}
			if local != nil {
				defer local.bind(r, p.account, stop)()
			}
			forward = l.move
			defer l.leave(p)
		}
		go writeLoop(ctx, c, p, stop)
		for {
			kind, b, err := c.Read(ctx)
			if err != nil {
				return
			}
			if kind != websocket.MessageBinary || !forward(p, b) {
				if p.account != "" {
					return
				} // release the seat before any close handshake
				c.Close(websocket.StatusPolicyViolation, "invalid or excessive traffic")
				return
			}
		}
	}
	mux.HandleFunc("GET "+playPath, serve)
	mux.HandleFunc("GET "+rankedPath, serve)
	return mux
}

func main() {
	addr := flag.String("listen", "127.0.0.1:17861", "private address behind the TLS proxy")
	store := flag.String("season-dir", "", "private persistent directory for one ranked season")
	socket := flag.String("accounts-socket", "", "trusted local account authority")
	worker := flag.String("referee", "/shards-referee", "absolute path to the ranked physics worker")
	local := flag.Bool("players", false, "use private game accounts and token ledger")
	action := flag.String("state", "", "offline init, snapshot backup, or restore into an empty directory")
	file := flag.String("snapshot", "", "absolute backup file path")
	rules := demoRules
	flag.Int64Var(&rules.Initial, "welcome-tokens", rules.Initial, "one registration grant")
	flag.Int64Var(&rules.Daily, "daily-tokens", rules.Daily, "one daily grant")
	flag.Int64Var(&rules.Entry, "ranked-cost", rules.Entry, "entry per participant")
	flag.Int64Var(&rules.ResetHour, "reset-hour", rules.ResetHour, "hour of day, UTC+8")
	flag.Parse()
	if *action != "" {
		if err := stateTask(*store, *action, *file); err != nil {
			log.Fatal(err)
		}
		return
	}
	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()
	var ranked *league
	if *local || *store != "" || *socket != "" {
		if !filepath.IsAbs(*store) || (*local && *socket != "") || (!*local && !filepath.IsAbs(*socket)) || !filepath.IsAbs(*worker) {
			log.Fatal("set an absolute season directory and referee and choose one identity provider")
		}
		if _, err := exec.LookPath(*worker); err != nil {
			log.Fatal(err)
		}
		dir, err := os.Open(*store)
		if err != nil {
			log.Fatal(err)
		}
		defer dir.Close()
		if err = syscall.Flock(int(dir.Fd()), syscall.LOCK_EX|syscall.LOCK_NB); err != nil {
			log.Fatal("season directory unavailable")
		}
		book, err := loadStandings(filepath.Join(*store, "standings.json"))
		if err != nil {
			log.Fatal(err)
		}
		var players accounts
		if *local {
			players, err = newHouse(book, rules)
			if err != nil {
				log.Fatal(err)
			}
		} else {
			info, err := os.Stat(*socket)
			if err != nil || info.Mode()&os.ModeSocket == 0 || book.Ledger != nil {
				log.Fatal("external provider requires its own ratings directory and authority socket")
			}
			players = localProvider(*socket)
		}
		ranked = newLeague(ctx, players, book, *worker)
	}
	ln, err := net.Listen("tcp", *addr)
	if err != nil {
		log.Fatal(err)
	}
	s := &http.Server{Handler: tableRoutes(ctx, &floor{}, ranked), ReadHeaderTimeout: 5 * time.Second, IdleTimeout: 15 * time.Second, MaxHeaderBytes: 8192}
	go func() {
		<-ctx.Done()
		s.Close()
	}()
	fmt.Printf("Listening on %s\n", ln.Addr())
	if err := s.Serve(ln); err != http.ErrServerClosed {
		log.Fatal(err)
	}
}
