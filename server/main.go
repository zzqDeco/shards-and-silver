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
	"sync"
	"syscall"
	"time"

	"github.com/coder/websocket"
)

const playPath = "/shards/v1/play"
const rankedPath = "/shards/v1/ranked"

func sendPacket(ctx context.Context, c *websocket.Conn, b []byte) error {
	send, cancel := context.WithTimeout(ctx, 4*time.Second)
	defer cancel()
	return c.Write(send, websocket.MessageBinary, b)
}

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
			err = sendPacket(ctx, c, b)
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

type tableMux struct {
	*http.ServeMux
	sockets sync.WaitGroup
}

// Even if every casual queue has three seats occupied, leave a socket
// for the fourth player who can start one of them.
const (
	visitorSlots           = tableCount*(seats-1) + 1
	maxReturningPerAccount = 2
	maxMembersPerAccount   = 2
	maxVisitorsPerHost     = 6
	maxLookupsPerHost      = 4
)

func remoteHost(addr string) (host string, loopback bool) {
	h, _, err := net.SplitHostPort(addr)
	if err != nil {
		h = addr
	}
	ip := net.ParseIP(h)
	return h, ip != nil && ip.IsLoopback()
}

func tableRoutes(parent context.Context, f *floor, l *league) *tableMux {
	mux := &tableMux{ServeMux: http.NewServeMux()}
	visitors := make(chan struct{}, visitorSlots)
	members := make(chan struct{}, 12)
	entries := make(chan struct{}, 12)
	returning := make(chan struct{}, 4*seats)
	lookups := make(chan struct{}, 8)
	var (
		slotMu          sync.Mutex
		returningCounts = map[string]int{}
		memberCounts    = map[string]int{}
		visitorHosts    = map[string]int{}
		lookupHosts     = map[string]int{}
	)
	acquirePool := func(pool chan struct{}, counts map[string]int, key string, limit int) (func(), bool) {
		slotMu.Lock()
		if key != "" && counts[key] >= limit {
			slotMu.Unlock()
			return nil, false
		}
		select {
		case pool <- struct{}{}:
			if key != "" {
				counts[key]++
			}
			slotMu.Unlock()
			var once sync.Once
			return func() {
				once.Do(func() {
					slotMu.Lock()
					<-pool
					if key != "" {
						if counts[key] <= 1 {
							delete(counts, key)
						} else {
							counts[key]--
						}
					}
					slotMu.Unlock()
				})
			}, true
		default:
			slotMu.Unlock()
			return nil, false
		}
	}
	var local *house
	if l != nil {
		local, _ = l.accounts.(*house)
		if local != nil {
			mux.HandleFunc("POST "+accountPath+"{action}", func(w http.ResponseWriter, r *http.Request) { local.account(w, r, l) })
		} else if remote, ok := l.accounts.(*provider); ok {
			mux.HandleFunc("POST "+accountPath+"active", remote.activeSeatHandler(l))
		}
	}
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, r *http.Request) {
		if l != nil && l.book != nil && l.book.failedAtomic.Load() {
			w.WriteHeader(503)
			return
		}
		w.WriteHeader(http.StatusNoContent)
	})
	serve := func(w http.ResponseWriter, r *http.Request) {
		// Count before upgrade. HTTP Shutdown waits for normal requests,
		// but stops tracking a socket as soon as it has been hijacked.
		mux.sockets.Add(1)
		defer mux.sockets.Done()
		host, loopback := remoteHost(r.RemoteAddr)
		hostKey := host
		if loopback {
			hostKey = ""
		}
		var account string
		if l != nil && r.URL.Path == rankedPath {
			// Verify the identity, not the presence of a bearer header,
			// before consuming a member or reconnect slot.
			if local == nil {
				releaseLookup, ok := acquirePool(lookups, lookupHosts, hostKey, maxLookupsPerHost)
				if !ok {
					http.Error(w, "busy", http.StatusServiceUnavailable)
					return
				}
				account = func() string {
					defer releaseLookup()
					return l.accounts.identify(r)
				}()
			} else {
				account = local.identify(r)
			}
		}
		var releaseSlot func()
		var ok bool
		if account != "" {
			if l.admitted(account) {
				releaseSlot, ok = acquirePool(returning, returningCounts, account, maxReturningPerAccount)
			} else {
				releaseSlot, ok = acquirePool(members, memberCounts, account, maxMembersPerAccount)
			}
		} else {
			releaseSlot, ok = acquirePool(visitors, visitorHosts, hostKey, maxVisitorsPerHost)
		}
		if !ok {
			http.Error(w, "busy", http.StatusServiceUnavailable)
			return
		}
		defer func() { releaseSlot() }()
		c, err := websocket.Accept(w, r, nil)
		if err != nil {
			return
		}
		defer c.CloseNow()
		c.SetReadLimit(snapshotBytes)
		ctx, stop := context.WithTimeout(parent, 3*time.Hour+30*time.Minute)
		defer stop()
		hello, done := context.WithTimeout(ctx, 5*time.Second)
		kind, b, err := c.Read(hello)
		done()
		if err != nil {
			return
		}
		if kind != websocket.MessageBinary || len(b) < 4 ||
			b[0] != 'S' || b[2] != protocolVersion ||
			(b[1] == 'S' && !casualTable(b[3])) || (b[1] == 'U' && !rankedTable(b[3])) ||
			(b[3] != randomTable && b[3] >= tableCount) ||
			!(len(b) == 4 && (b[1] == 'S' || b[1] == 'P') || len(b) == 12 && (b[1] == 'R' || b[1] == 'U' || b[1] == 'G')) {
			c.Close(websocket.StatusPolicyViolation, fmt.Sprintf("expected protocol %d and layout", protocolVersion))
			return
		}
		// The production casual proxy intentionally strips Authorization.
		// Keep game sessions and the player store on a separate path.
		if (r.URL.Path == rankedPath && b[1] == 'S') || (l != nil && r.URL.Path == playPath && b[1] != 'S') {
			c.Close(websocket.StatusPolicyViolation, "wrong table path")
			return
		}
		// Long-lived ranked entries must not pin the slots for short
		// profile requests or clients resuming their original seat.
		if b[1] == 'R' && account != "" {
			select {
			case entries <- struct{}{}:
				releaseSlot()
				var once sync.Once
				releaseSlot = func() {
					once.Do(func() { <-entries })
				}
			default:
				c.Close(websocket.StatusTryAgainLater, "ranked queue busy")
				return
			}
		}
		p := &player{account: account, detailed: r.Header.Get("X-Shards-Results") == "2", out: make(chan []byte, 32), stop: stop}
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
				if sendPacket(ctx, c, reply) == nil {
					c.Close(websocket.StatusNormalClosure, "request completed")
				}
				return
			}
			if local != nil {
				defer local.bind(r, p.account, stop)()
			}
			forward = l.move
			defer l.leave(p)
		}
		mux.sockets.Add(1)
		go func() {
			defer mux.sockets.Done()
			writeLoop(ctx, c, p, stop)
		}()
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
	mux := tableRoutes(ctx, &floor{}, ranked)
	s := &http.Server{
		Handler:           mux,
		BaseContext:       func(net.Listener) context.Context { return ctx },
		ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout:       8 * time.Second,
		WriteTimeout:      12 * time.Second,
		IdleTimeout:       15 * time.Second,
		MaxHeaderBytes:    8192,
	}
	drained := make(chan struct{})
	go func() {
		<-ctx.Done()
		// Let in-flight account changes send their one-time responses.
		shutdownCtx, done := context.WithTimeout(context.Background(), 15*time.Second)
		defer done()
		if err := s.Shutdown(shutdownCtx); err != nil {
			log.Printf("HTTP shutdown: %v", err)
		}
		close(drained)
	}()
	fmt.Printf("Listening on %s\n", ln.Addr())
	err = s.Serve(ln)
	stop()
	<-drained
	mux.sockets.Wait()
	if ranked != nil {
		ranked.wait()
	}
	if err != http.ErrServerClosed {
		log.Fatal(err)
	}
}
