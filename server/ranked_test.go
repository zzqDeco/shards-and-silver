package main

import (
	"bytes"
	"context"
	"errors"
	"math"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/coder/websocket"
)

// Each loopback listener represents a different already-identified player.
// Values exist in memory only and have no economic meaning.
type sampleAccounts struct {
	mu         sync.Mutex
	names      map[string]string
	gifts      map[string]uint64
	admissions int
	period     uint64
}

func (a *sampleAccounts) identify(r *http.Request) string {
	return a.names[r.Context().Value(http.LocalAddrContextKey).(interface{ String() string }).String()]
}
func (a *sampleAccounts) status(id string, layout byte) profile {
	p := profile{period: a.period, offer: 51, balance: "80", gift: "7", fee: "3", eligible: true}
	if a.gifts[id] == p.period {
		p.claimed = true
		p.balance = "87"
	}
	return p
}
func (a *sampleAccounts) view(_ context.Context, id string, layout byte) (profile, error) {
	a.mu.Lock()
	defer a.mu.Unlock()
	return a.status(id, layout), nil
}
func (a *sampleAccounts) claim(_ context.Context, id string, layout byte, period uint64) (profile, error) {
	a.mu.Lock()
	defer a.mu.Unlock()
	if period != a.period {
		return profile{}, errors.New("expired period")
	}
	a.gifts[id] = period
	return a.status(id, layout), nil
}
func (a *sampleAccounts) authorize(_ context.Context, match uint64, layout byte, ids [seats]string, offers [seats]uint64) error {
	a.mu.Lock()
	defer a.mu.Unlock()
	for i, id := range ids {
		if a.status(id, layout).offer != offers[i] {
			return errors.New("expired offer")
		}
	}
	a.admissions++
	return nil
}

type arena struct {
	*testing.T
	ctx      context.Context
	l        *league
	a        *sampleAccounts
	urls     [seats + 1]string
	sessions [seats + 1]string
	offers   [seats]uint64
	dealt    byte
}

func isolated(t *testing.T, worker string) *arena {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 4*time.Minute)
	b, err := loadStandings(filepath.Join(t.TempDir(), "standings.json"))
	if err != nil {
		t.Fatal(err)
	}
	a := &sampleAccounts{names: map[string]string{}, gifts: map[string]uint64{}, period: 14}
	s := &arena{T: t, ctx: ctx, a: a, l: newLeague(ctx, a, b, worker)}
	s.l.pick = func() byte { return 0 }
	handler := tableRoutes(ctx, &floor{}, s.l)
	for i := range s.urls {
		h := httptest.NewServer(handler)
		t.Cleanup(h.Close)
		a.names[h.Listener.Addr().String()] = strconv.Itoa(i)
		s.urls[i] = strings.Replace(h.URL, "http:", "ws:", 1) + playPath
	}
	t.Cleanup(func() { cancel(); s.l.wait() })
	return s
}
func (s *arena) open(i int, op byte, layout byte, order uint64) *websocket.Conn {
	s.Helper()
	var opt websocket.DialOptions
	if token := s.sessions[i]; token != "" {
		opt.HTTPHeader = http.Header{"Authorization": {"Bearer " + token}, "X-Shards-Results": {"2"}}
	}
	url := s.urls[i]
	if op != 'S' {
		url = strings.TrimSuffix(url, playPath) + rankedPath
	}
	c, _, err := websocket.Dial(s.ctx, url, &opt)
	if err != nil {
		s.Fatal(err)
	}
	s.Cleanup(func() { c.CloseNow() })
	msg := []byte{'S', op, protocolVersion, layout}
	if op != 'S' && op != 'P' {
		msg = le.AppendUint64(msg, order)
	}
	s.send(c, msg)
	return c
}
func (s *arena) send(c *websocket.Conn, msg []byte) {
	s.Helper()
	if err := c.Write(s.ctx, websocket.MessageBinary, msg); err != nil {
		s.Fatal(err)
	}
}
func (s *arena) read(c *websocket.Conn) []byte {
	s.Helper()
	ctx, cancel := context.WithTimeout(s.ctx, 4*time.Second)
	defer cancel()
	_, b, err := c.Read(ctx)
	if err != nil {
		s.Fatal(err)
	}
	return b
}
func (s *arena) until(c *websocket.Conn, kind byte) []byte {
	s.Helper()
	for range 128 {
		b := s.read(c)
		if b[0] == kind {
			return b
		}
		if b[0] != 'W' && b[0] != 'P' && len(b) != snapshotBytes {
			s.Fatalf("unexpected packet %v", b)
		}
	}
	s.Fatalf("missing %c", kind)
	return nil
}

func TestGiftAndIsolation(t *testing.T) {
	b := local(t)
	c, _, err := websocket.Dial(b.ctx, strings.Replace(b.s.URL, "https:", "wss:", 1)+playPath, &websocket.DialOptions{HTTPClient: b.s.Client()})
	if err != nil {
		t.Fatal(err)
	}
	defer c.CloseNow()
	b.send(c, []byte{'S', 'P', protocolVersion, 0})
	b.expect(c, 'U')
	s := isolated(t, "")
	query := func(i int, op byte, order uint64) []byte {
		c := s.open(i, op, 0, order)
		defer c.CloseNow()
		return s.read(c)
	}
	v := query(0, 'P', 0)
	if len(v) != 98 || v[1] != 2 || le.Uint32(v[22:]) != 0 {
		t.Fatal(v)
	}
	if query(0, 'G', 13)[0] != 'U' || query(0, 'R', 2)[0] != 'X' {
		t.Fatal("old offer")
	}
	claim := query(0, 'G', 14)
	if claim[1] != 3 || string(claim[26:28]) != "87" || !bytes.Equal(claim, query(0, 'G', 14)) ||
		!bytes.Equal(claim, query(0, 'P', 0)) || !bytes.Equal(v, query(1, 'P', 0)) {
		t.Fatal("claim deduplication")
	}
	for i := range seats {
		c := s.open(i, 'S', 0, 0)
		got := s.read(c)
		if i < seats-1 && got[0] != 'W' || i == seats-1 && got[0] != 'S' {
			t.Fatal(got)
		}
	}
	if s.a.admissions != 0 || s.l.book.Next != 0 || len(s.l.book.Ratings) != 0 {
		t.Fatal("casual touched ranked")
	}
}

func withWorker(t *testing.T) *arena {
	path := os.Getenv("SHARDS_REFEREE")
	if path == "" {
		t.Skip("set SHARDS_REFEREE to a locally built worker")
	}
	s := isolated(t, path)
	s.l.tick = 2 * time.Millisecond
	return s
}
func (s *arena) seat(layout byte) ([seats]*websocket.Conn, uint64) {
	s.Helper()
	if s.l != nil {
		s.l.mu.Lock()
		s.l.pick = func() byte { return layout }
		s.l.mu.Unlock()
	}
	var c [seats]*websocket.Conn
	var id uint64
	for i := range c {
		offer := s.offers[i]
		if offer == 0 {
			offer = 51
		}
		c[i] = s.open(i, 'R', randomTable, offer)
		if i < seats-1 {
			if msg := s.until(c[i], 'W'); msg[1] != byte(i+1) {
				s.Fatal("premature start or wrong queue count")
			}
		}
		if i == 0 && s.read(s.open(0, 'R', randomTable, offer))[0] != 'X' {
			s.Fatal("duplicate entrant")
		}
	}
	for i, p := range c {
		msg := s.until(p, 'S')
		if len(msg) != 11 || !rankedTable(msg[10]) || s.l != nil && msg[10] != layout || i != 0 && msg[10] != s.dealt || msg[1] != byte(i+1) || i > 0 && id != le.Uint64(msg[2:]) {
			s.Fatal("seat mismatch", msg)
		}
		s.dealt = msg[10]
		id = le.Uint64(msg[2:])
	}
	return c, id
}

// An observing player can now leave without broadcasting a pause. Synchronize
// on the server seeing that specific socket close, not a timer on the client.
func (s *arena) waitMissing(i int) {
	s.Helper()
	until := time.Now().Add(3 * time.Second)
	for time.Now().Before(until) {
		s.l.mu.Lock()
		g := s.l.active
		gone := g != nil && g.peers[i] == nil && !g.missingSince[i].IsZero()
		s.l.mu.Unlock()
		if gone {
			return
		}
		time.Sleep(time.Millisecond)
	}
	s.Fatalf("seat %d did not disconnect", i+1)
}

func TestRankedNativeMatch(t *testing.T) {
	for layout := byte(0); layout < 2; layout++ {
		s := withWorker(t)
		c, id := s.seat(layout)
		// Even seat 1 cannot submit a client-simulated finish.
		bad := make([]byte, snapshotBytes)
		bad[28] = 7
		bad[64] = 18
		s.send(c[0], bad)
		s.waitMissing(0)
		if s.read(s.open(seats, 'U', layout, id))[0] != 'X' || s.read(s.open(0, 'U', layout, id+1))[0] != 'X' {
			t.Fatal("seat stolen")
		}
		c[0] = s.open(0, 'U', layout, id)
		s.until(c[0], 'S')
		for i, p := range c {
			move := make([]byte, moveBytes)
			move[0], move[4], move[8] = byte(i+1), layout, 4
			s.send(p, move)
		}
		var last uint32
		var rejected bool
		var settled [3]bool
		for {
			b := s.read(c[0])
			if b[0] == 'T' {
				var final [seats]uint32
				for i, p := range c {
					if i != 0 {
						b = s.read(p)
					}
					if len(b) != 13 || b[0] != 'T' {
						t.Fatal("no receipt")
					}
					frame := s.read(p)
					if len(frame) != snapshotBytes || frame[28] != 7 {
						t.Fatal("no final")
					}
					var scores [seats]uint32
					for j := range scores {
						scores[j] = le.Uint32(frame[64+4*j:])
					}
					if i != 0 && scores != final {
						t.Fatal("split final")
					}
					final = scores
					if le.Uint32(b[5:]) != s.l.book.lookup(strconv.Itoa(i)).LP {
						t.Fatal("LP not committed")
					}
				}
				if !rejected || settled != [3]bool{true, true, true} || s.a.admissions != 1 || len(s.l.book.Receipts) != 1 || s.l.book.Receipts[id].Result.Scores != final {
					t.Fatal("bad result", settled, final)
				}
				c[1].CloseNow()
				// A seat can fetch the last receipt again without another settlement.
				until := time.Now().Add(time.Second)
				for {
					s.l.mu.Lock()
					missing := s.l.active == nil && s.l.results[id] != nil && s.l.results[id].peers[1] == nil
					s.l.mu.Unlock()
					if missing {
						break
					}
					if time.Now().After(until) {
						t.Fatal("seat did not leave")
					}
					time.Sleep(time.Millisecond)
				}
				rejoined := s.open(1, 'U', layout, id)
				s.until(rejoined, 'S')
				received := s.until(rejoined, 'T')
				if le.Uint32(received[9:]) != s.l.book.lookup("1").Played || s.read(rejoined)[28] != 7 || len(s.l.book.Receipts) != 1 {
					t.Fatal("duplicate settlement")
				}
				t.Logf("layout %d shots %d server totals %v", layout, last, final)
				break
			}
			for i := 1; i < seats; i++ {
				x := s.read(c[i])
				// The server rewrites the recipient seat, never the simulation.
				if len(x) != snapshotBytes || x[roleOffset] != byte(i+1) || !bytes.Equal(x[:roleOffset], b[:roleOffset]) || !bytes.Equal(x[roleOffset+4:], b[roleOffset+4:]) {
					t.Fatal("seat routing", i, len(x))
				}
			}
			if b[28] == 6 {
				settled[b[36]] = true
			}
			if b[28] != 4 {
				continue
			}
			serial := le.Uint32(b[32:])
			if serial < last {
				continue
			}
			if serial != last {
				t.Fatal("non-unit serial advance")
			}
			m := bytes.Clone(b[20:64])
			m[0] = b[12] + 1
			le.PutUint32(m[20:], math.Float32bits(1))
			le.PutUint32(m[24:], 0)
			le.PutUint32(m[28:], math.Float32bits(.36))
			le.PutUint32(m[32:], 0)
			le.PutUint32(m[36:], math.Float32bits(.55))
			m[40] = 1
			if !rejected {
				// No progress with a malformed power value.
				le.PutUint32(m[36:], math.Float32bits(2))
				s.send(c[b[12]], m)
				rejected = true
				continue
			}
			s.send(c[b[12]], m)
			last++
			s.send(c[b[12]], m) // repeat the same serial
		}
	}
}

func TestLegacyTimeout(t *testing.T) {
	s := withWorker(t)
	s.l.grace = 50 * time.Millisecond
	c, id := s.seat(0)
	for i, p := range c {
		move := make([]byte, moveBytes)
		move[0], move[8] = byte(i+1), 4
		s.send(p, move)
	}
	s.until(c[0], seats)
	// Seat one must play inside the accelerated 50 ms aim clock. Otherwise
	// its own timeout wins the race with seat two's disconnect budget.
	s.send(c[0], openingShot())
	c[1].CloseNow()
	s.until(c[0], 'D')
	if s.read(s.open(1, 'U', 0, id))[0] != 'X' || s.l.book.Receipts[id].Forfeits != 2 {
		t.Fatalf("timeout not final, forfeits=%04b", s.l.book.Receipts[id].Forfeits)
	}
}

// Hold the fourth writer at the actual outbound queue. Kernel socket buffers
// vary by platform and would make a fixed sleep an unreliable regression test.
func TestRankedSlowSeat(t *testing.T) {
	s := withWorker(t)
	c := [seats - 1]*websocket.Conn{}
	for i := range c {
		c[i] = s.open(i, 'R', randomTable, 51)
		s.until(c[i], 'W')
	}
	slow := &player{account: "3", offer: 51, out: make(chan []byte, 32)}
	if !s.l.queue(slow) {
		t.Fatal("fourth seat refused")
	}
	welcome := s.until(c[0], 'S')
	id := le.Uint64(welcome[2:])
	s.until(c[1], 'S')
	s.until(c[2], 'S')
	if b := <-slow.out; len(b) != 11 || b[10] != 0 || b[1] != seats || le.Uint64(b[2:]) != id {
		t.Fatal("lost seating")
	}
	ready := make([]byte, moveBytes)
	ready[8] = 4
	for i, p := range c {
		ready[0] = byte(i + 1)
		s.send(p, ready)
	}
	ready[0] = seats
	if !s.l.move(slow, ready) {
		t.Fatal("ready refused")
	}
	for tick := range 4 * cap(slow.out) {
		for i, p := range c {
			b := s.read(p)
			if len(b) != snapshotBytes || b[roleOffset] != byte(i+1) || b[28] != 4 {
				t.Fatalf("seat %d lost live play on tick %d (packet %d)", i+1, tick, b[0])
			}
		}
		if tick >= 64 && tick%8 == 0 {
			if b := <-slow.out; len(b) != snapshotBytes || b[roleOffset] != seats {
				t.Fatal("slow reader lost its seat")
			}
		}
	}
	s.l.leave(slow)
	for i, p := range c {
		if b := s.read(p); len(b) != snapshotBytes || b[roleOffset] != byte(i+1) || b[28] != 4 {
			t.Fatal("a missing observer stalled the table")
		}
	}
	back := s.open(3, 'U', 0, id)
	if b := s.until(back, 'S'); b[1] != seats || le.Uint64(b[2:]) != id {
		t.Fatal("resumed a different seat or table")
	}
	for _, p := range []*websocket.Conn{c[0], c[1], c[2], back} {
		if len(s.read(p)) != snapshotBytes {
			t.Fatal("interrupted physics at rejoin")
		}
	}
	if s.a.admissions != 1 {
		t.Fatal("charged again")
	}
}

func TestRankedMissedTurnAndReturn(t *testing.T) {
	s := withWorker(t)
	c, id := s.seat(0)
	c[0].CloseNow()
	s.waitMissing(0)
	for i := 1; i < seats; i++ {
		ready := make([]byte, moveBytes)
		ready[0], ready[8] = byte(i+1), 4
		s.send(c[i], ready)
	}
	first := s.until(c[1], seats)
	if first[12] != 0 || first[28] != 4 || s.until(c[1], 'P')[1] != 1 {
		t.Fatal("did not wait for the first seat")
	}
	start := time.Now()
	ctx, cancel := context.WithTimeout(s.ctx, 7*time.Second)
	defer cancel()
	_, msg, err := c[1].Read(ctx)
	if err != nil || !bytes.Equal(msg, []byte{'P', 0}) {
		t.Fatal("turn did not resume", err)
	}
	elapsed := time.Since(start)
	if elapsed < 4900*time.Millisecond || elapsed > 6*time.Second {
		t.Fatalf("expected a five-second wait, got %v", elapsed)
	}
	second := s.read(c[1])
	if len(second) != snapshotBytes || second[28] != 4 || second[12] != 1 ||
		le.Uint32(second[32:]) != 1 || le.Uint32(second[80:]) != 1 ||
		!bytes.Equal(first[132:snapshotBytes-8*36-4], second[132:snapshotBytes-8*36-4]) {
		t.Fatal("missed turn launched a crest or failed to consume exactly one shot")
	}
	c[0] = s.open(0, 'U', 0, id)
	if msg := s.until(c[0], 'S'); msg[1] != 1 || le.Uint64(msg[2:]) != id {
		t.Fatal("seat was not reserved")
	}
	s.send(c[0], openingShot()) // stale release for the missed turn
	next := openingShot()
	next[0], next[12] = 2, 1
	s.send(c[1], next)
	for {
		b := s.read(c[0])
		if len(b) != snapshotBytes || b[12] != 1 || b[80] != 1 {
			t.Fatal("stale release stole the turn")
		}
		if b[28] == 5 {
			if b[32] != 2 || b[84] != 1 || s.a.admissions != 1 {
				t.Fatal("incorrect shot or admission count")
			}
			break
		}
	}
	t.Logf("missed turn after %v, original seat returned on serial 1", elapsed)
}

func TestRankedBacklogKeepsControlOrder(t *testing.T) {
	p := &player{out: make(chan []byte, 32)}
	game := contest{frame: make([]byte, snapshotBytes)}
	game.peers[0] = p
	for range 100 {
		game.sendFrame(0)
	}
	game.notify(1)
	game.notify(0)
	game.finished = time.Now()
	game.receipt.After[0].Played = 1
	game.frame[28] = 7
	game.sendFrame(0)
	close(p.out)
	var control [][]byte
	for b := range p.out {
		if len(b) != snapshotBytes || b[28] == 7 {
			control = append(control, b)
		}
	}
	if len(control) != 4 || !bytes.Equal(control[0], []byte{'P', 1}) || !bytes.Equal(control[1], []byte{'P', 0}) ||
		len(control[2]) != 13 || control[2][0] != 'T' || le.Uint32(control[2][9:]) != 1 ||
		len(control[3]) != snapshotBytes || control[3][28] != 7 {
		t.Fatal("backlog swallowed pause, resume, receipt or final frame")
	}
}

func TestRankedControlOverflowIsLocal(t *testing.T) {
	stopped := false
	slow := &player{out: make(chan []byte, 32), stop: func() { stopped = true }}
	fast := &player{out: make(chan []byte, 32)}
	game := contest{frame: make([]byte, snapshotBytes), finished: time.Now()}
	game.peers[0], game.peers[1] = slow, fast
	game.frame[28] = 7
	// A burst of pause/resume notices left one slot, too few for the pair.
	for i := range cap(slow.out) - 1 {
		slow.control([]byte{'P', byte(i % 2)})
	}
	game.sendFrame(0)
	game.sendFrame(1)
	if !stopped || len(slow.out) != cap(slow.out)-1 {
		t.Fatal("blocked seat received a partial result")
	}
	if len(fast.out) != 2 || (<-fast.out)[0] != 'T' || (<-fast.out)[28] != 7 {
		t.Fatal("blocked seat interrupted its neighbor")
	}
}

func TestMacReplay(t *testing.T) {
	name := os.Getenv("SHARDS_RANKED_CAPTURE")
	if name == "" {
		t.Skip("set SHARDS_RANKED_CAPTURE for a local four-client replay")
	}
	worker := os.Getenv("SHARDS_REFEREE")
	if worker == "" {
		t.Skip("set SHARDS_REFEREE")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 4*time.Minute)
	defer cancel()
	a := testHouse(t, demoRules)
	l := newLeague(ctx, a, a.book, worker)
	l.pick = func() byte { return 0 }
	router := tableRoutes(ctx, &floor{}, l)
	// Each loopback-only test listener carries one isolated account.
	// Sessions never enter the child process, captures or command line.
	var urls [seats]string
	for i, name := range []string{"apple", "berry", "cherry", "date"} {
		_, auth := fixtureUser(t, a, name)
		h := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			r.Header.Set("Authorization", "Bearer "+auth.Session)
			router.ServeHTTP(w, r)
		}))
		defer h.Close()
		urls[i] = strings.Replace(h.URL, "http:", "ws:", 1) + playPath
	}
	cmd := exec.CommandContext(ctx, "scripts/replay.py", "--ranked", "--bilingual", "--out", "captures/"+name)
	cmd.Dir = ".."
	cmd.Env = append(os.Environ(), "SHARDS_FIXTURES="+strings.Join(urls[:], ","))
	// Drop one observing seat mid-shot. The real client must rejoin this
	// match to complete the replay, without submitting another admission.
	dropped := make(chan struct{})
	go func() {
		poll := time.NewTicker(25 * time.Millisecond)
		defer poll.Stop()
		for {
			select {
			case <-ctx.Done():
				return
			case <-poll.C:
			}
			l.mu.Lock()
			table := l.active
			if table != nil && table.frame != nil && table.frame[28] == 5 && table.peers[1] != nil {
				table.peers[1].stop()
				l.mu.Unlock()
				close(dropped)
				return
			}
			l.mu.Unlock()
		}
	}()
	data, err := cmd.CombinedOutput()
	select {
	case <-dropped:
	default:
		t.Errorf("missed the rolling disconnect")
	}
	if err != nil {
		t.Fatalf("%v %s", err, data)
	}
	book := a.book
	book.mu.Lock()
	defer book.mu.Unlock()
	if len(book.Ledger.Admissions) != 1 || len(book.Receipts) != 1 {
		t.Fatal("duplicate or missing admission/result")
	}
	entry := book.Receipts[1]
	if entry.Forfeits != 0 || entry.Awards != prizes(1, demoRules.Entry, entry.Result.Scores, 0) {
		t.Fatal("incorrect awards after rejoin")
	}
	for i, id := range entry.Result.Players {
		w := book.Ledger.Players[id]
		if w.Claimed == 0 || w.Balance != demoRules.Initial+demoRules.Daily-demoRules.Entry+entry.Awards[i] {
			t.Fatalf("incorrect grant or payout for seat %d", i+1)
		}
	}
	t.Log("prizes by seat", entry.Awards)
	t.Log(string(data))
}

func openingShot() []byte {
	move := make([]byte, moveBytes)
	move[0], move[8], move[40] = 1, 4, 1
	le.PutUint32(move[20:], math.Float32bits(1))
	le.PutUint32(move[28:], math.Float32bits(.36))
	le.PutUint32(move[36:], math.Float32bits(.55))
	return move
}

func TestRollingReconnect(t *testing.T) {
	s := withWorker(t)
	s.l.tick = 10 * time.Millisecond
	c, id := s.seat(0)
	for i, p := range c {
		move := make([]byte, moveBytes)
		move[0], move[8] = byte(i+1), 4
		s.send(p, move)
	}
	s.until(c[0], seats)
	s.send(c[0], openingShot())
	for {
		if s.read(c[0])[28] == 5 {
			break
		}
	}
	c[1].CloseNow()
	s.waitMissing(1)
	if s.read(s.open(1, 'U', 1, id))[0] != 'X' || s.read(s.open(0, 'U', 0, id))[0] != 'U' {
		t.Fatal("wrong layout or occupied seat")
	}
	before := s.read(c[0])
	after := s.read(c[0])
	if len(before) != snapshotBytes || len(after) != snapshotBytes || before[28] != 5 || after[28] != 5 ||
		after[32] != 1 || le.Uint32(after[116:]) <= le.Uint32(before[116:]) {
		t.Fatal("rolling stopped or repeated when the observer dropped")
	}
	c[1] = s.open(1, 'U', 0, id)
	msg := s.until(c[1], 'S')
	if msg[1] != 2 || le.Uint64(msg[2:]) != id {
		t.Fatal("wrong rejoin")
	}
	current := s.read(c[1])
	if len(current) != snapshotBytes || current[roleOffset] != 2 || current[32] != 1 ||
		le.Uint32(current[116:]) < le.Uint32(after[116:]) {
		t.Fatal("returning observer received a stale frame")
	}
	current[roleOffset] = 1
	for !bytes.Equal(current, after) {
		after = s.read(c[0])
		if len(after) != snapshotBytes || le.Uint32(after[116:]) > le.Uint32(current[116:]) {
			t.Fatal("rejoined seat diverged from the active player")
		}
	}
}

// Same identity, ledger and referee used by -players, with only the clock
// accelerated. Exercise a cancelled match followed by a completed one.
func TestPaidTable(t *testing.T) {
	t.Run("connected", func(t *testing.T) { paidTable(t, false) })
	t.Run("away-at-finish", func(t *testing.T) { paidTable(t, true) })
}

func paidTable(t *testing.T, awayAtFinish bool) {
	path := os.Getenv("SHARDS_REFEREE")
	if path == "" {
		t.Skip("set SHARDS_REFEREE")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 40*time.Second)
	defer cancel()
	a := testHouse(t, demoRules)
	l := newLeague(ctx, a, a.book, path)
	l.grace = 150 * time.Millisecond
	l.tick = 2 * time.Millisecond
	h := httptest.NewServer(tableRoutes(ctx, &floor{}, l))
	defer h.Close()
	s := &arena{T: t, ctx: ctx, l: l}
	var ids [seats]string
	for i, name := range []string{"apple", "berry", "cherry", "date"} {
		id, auth := fixtureUser(t, a, name)
		ids[i] = id
		s.urls[i] = strings.Replace(h.URL, "http:", "ws:", 1) + playPath
		s.sessions[i] = auth.Session
		profile := s.open(i, 'P', 0, 0)
		s.offers[i] = le.Uint64(s.read(profile)[10:])
		profile.CloseNow()
	}
	// A queued player may leave for free.
	queue := s.open(0, 'R', randomTable, s.offers[0])
	s.until(queue, 'W')
	queue.CloseNow()
	until := time.Now().Add(2 * time.Second)
	for {
		l.mu.Lock()
		empty := len(l.line) == 0
		l.mu.Unlock()
		if empty {
			break
		}
		if time.Now().After(until) {
			t.Fatal("queue did not drain")
		}
		time.Sleep(time.Millisecond)
	}
	balances(t, a.book, ids, [seats]int64{10, 10, 10, 10})
	c, _ := s.seat(0)
	balances(t, a.book, ids, [seats]int64{5, 5, 5, 5})
	for _, client := range c {
		client.CloseNow()
	}
	until = time.Now().Add(3 * time.Second)
	for {
		l.mu.Lock()
		empty := l.active == nil
		l.mu.Unlock()
		if empty {
			break
		}
		if time.Now().After(until) {
			t.Fatal("empty table did not clear")
		}
		time.Sleep(time.Millisecond)
	}
	balances(t, a.book, ids, [seats]int64{10, 10, 10, 10})
	// The shortened disconnect deadline only speeds up the empty-table refund.
	l.mu.Lock()
	l.grace = 120 * time.Second
	l.mu.Unlock()
	c, id := s.seat(0)
	for i, client := range c {
		m := make([]byte, moveBytes)
		m[0], m[8] = byte(i+1), 4
		s.send(client, m)
	}
	var serial uint32
	away := false
	for {
		b := s.read(c[0])
		if b[0] == 'T' {
			if le.Uint32(b[9:]) != 1 {
				t.Fatal("placement missing")
			}
			for i, client := range c {
				if away && i == 3 {
					client = s.open(i, 'U', 0, id)
					if s.until(client, 'S')[1] != 4 {
						t.Fatal("unable to collect the original result")
					}
				}
				if i != 0 {
					if receipt := s.until(client, 'T'); receipt[13] != 0 || le.Uint32(receipt[9:]) != 1 {
						t.Fatal("an unexpired disconnect changed the result")
					}
				}
				if s.read(client)[28] != 7 {
					t.Fatal("no final")
				}
			}
			break
		}
		for i := 1; i < seats; i++ {
			if !away || i != 3 {
				s.read(c[i])
			}
		}
		if awayAtFinish && !away && b[28] == 6 && b[36] == 2 {
			c[3].CloseNow()
			s.waitMissing(3)
			away = true
		}
		if b[28] != 4 || le.Uint32(b[32:]) != serial {
			continue
		}
		m := bytes.Clone(b[20:64])
		m[0], m[40] = b[12]+1, 1
		le.PutUint32(m[20:], math.Float32bits(1))
		le.PutUint32(m[28:], math.Float32bits(.36))
		le.PutUint32(m[36:], math.Float32bits(.55))
		s.send(c[b[12]], m)
		serial++
	}
	entry := a.book.Receipts[id]
	if awayAtFinish != away || entry.Forfeits != 0 {
		t.Fatal("finish did not preserve all non-expired seats")
	}
	want := prizes(id, 5, entry.Result.Scores, 0)
	for i := range want {
		want[i] += 5
	}
	balances(t, a.book, ids, want)
	restored := reopen(t, filepath.Dir(a.book.path), demoRules)
	if restored.book.Ledger.Admissions[id].Status != "distributed" || len(restored.book.Receipts) != 1 || restored.book.lookup(ids[0]).Played != 1 {
		t.Fatal("non-atomic game result")
	}
	t.Logf("four authenticated players, dropped table refunded, %d shots, one paid result persisted", serial)
}
