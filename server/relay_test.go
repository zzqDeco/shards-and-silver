package main

import (
	"bytes"
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/coder/websocket"
)

type browser struct {
	*testing.T
	ctx context.Context
	s   *httptest.Server
}

func TestRankedHandshakeIsolation(t *testing.T) {
	a := testHouse(t, demoRules)
	owner, seated := fixtureUser(t, a, "seated")
	owner2, seated2 := fixtureUser(t, a, "seated2")
	var members [7]loginResponse
	for i := range members {
		_, members[i] = fixtureUser(t, a, "waiting"+string(rune('a'+i)))
	}
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	l := newLeague(ctx, a, a.book, "")
	now := time.Now()
	l.active = &contest{id: 12, ids: [seats]string{owner, owner2, "c", "d"}}
	l.active.missingSince[0] = now
	l.active.missingSince[1] = now
	mux := tableRoutes(ctx, &floor{}, l)
	h := httptest.NewServer(mux)
	defer func() {
		cancel()
		h.Close()
		mux.sockets.Wait()
	}()
	url := strings.Replace(h.URL, "http:", "ws:", 1)
	dialExpect := func(token string, wantStatus int) *websocket.Conn {
		t.Helper()
		opt := websocket.DialOptions{HTTPHeader: http.Header{"Authorization": {"Bearer " + token}}}
		conn, resp, err := websocket.Dial(ctx, url+rankedPath, &opt)
		if wantStatus == 0 {
			if err != nil {
				t.Fatal(err)
			}
			t.Cleanup(func() { conn.CloseNow() })
			return conn
		}
		if err == nil {
			conn.CloseNow()
			t.Fatalf("expected HTTP %d rejection, got upgrade", wantStatus)
		}
		if resp == nil || resp.StatusCode != wantStatus {
			t.Fatalf("unexpected handshake rejection: resp=%v err=%v", resp, err)
		}
		return nil
	}
	// Fill all visitorSlots on loopback; verify the next visitor is refused.
	for range visitorSlots {
		dialExpect(strings.Repeat("x", 43), 0)
	}
	dialExpect(strings.Repeat("x", 43), http.StatusServiceUnavailable)
	s := &arena{T: t, ctx: ctx}
	s.urls[0], s.sessions[0] = url+playPath, members[0].Session
	profile := s.open(0, 'P', 0, 0)
	if got := s.read(profile); got[0] != 'A' {
		t.Fatal("visitor sockets denied a signed-in player")
	}
	profile.CloseNow()
	// Per-account cap on members: each member may hold at most 2 concurrent sockets,
	// so 6 distinct members fill the 12 global member slots without one starving others.
	for i := range 6 {
		dialExpect(members[i].Session, 0)
		dialExpect(members[i].Session, 0)
		dialExpect(members[i].Session, http.StatusServiceUnavailable)
	}
	// Global members pool (12) is now full; a 7th member is refused.
	dialExpect(members[6].Session, http.StatusServiceUnavailable)
	// Admitted seated accounts still have their dedicated returning pool (cap 16, 2 per account).
	dialExpect(seated2.Session, 0)
	dialExpect(seated2.Session, 0)
	dialExpect(seated2.Session, http.StatusServiceUnavailable)
	s.sessions[0] = seated.Session
	if got := s.read(s.open(0, 'U', 0, 12)); got[0] != 'S' || got[1] != 1 {
		t.Fatal("reserved reconnect socket unavailable")
	}
}

func TestPerHostVisitorAndLookupCaps(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	// Verify remoteHost distinguishes loopback from non-loopback peers.
	if h, lb := remoteHost("127.0.0.1:4321"); h != "127.0.0.1" || !lb {
		t.Fatalf("loopback v4 misclassified: %q %v", h, lb)
	}
	if h, lb := remoteHost("[::1]:4321"); h != "::1" || !lb {
		t.Fatalf("loopback v6 misclassified: %q %v", h, lb)
	}
	if h, lb := remoteHost("198.51.100.7:4321"); h != "198.51.100.7" || lb {
		t.Fatalf("public host misclassified: %q %v", h, lb)
	}
	// Block identify() for an external provider to verify per-host lookup cap (4 of 8).
	started := make(chan struct{}, 8)
	release := make(chan struct{})
	blocking := &blockingAccounts{started: started, release: release}
	l := newLeague(ctx, blocking, &standings{}, "")
	mux := tableRoutes(ctx, &floor{}, l)
	defer func() {
		close(release)
		mux.sockets.Wait()
	}()
	for range maxLookupsPerHost {
		go func() {
			req := httptest.NewRequest(http.MethodGet, rankedPath, nil)
			req.RemoteAddr = "198.51.100.20:1000"
			mux.ServeHTTP(httptest.NewRecorder(), req)
		}()
	}
	for range maxLookupsPerHost {
		select {
		case <-started:
		case <-time.After(2 * time.Second):
			t.Fatal("lookup slots did not start")
		}
	}
	// 5th concurrent lookup from the same non-loopback host is rejected with 503.
	req := httptest.NewRequest(http.MethodGet, rankedPath, nil)
	req.RemoteAddr = "198.51.100.20:1001"
	w := httptest.NewRecorder()
	mux.ServeHTTP(w, req)
	if w.Code != http.StatusServiceUnavailable {
		t.Fatalf("same-host 5th lookup = %d, want 503", w.Code)
	}
	// A different non-loopback host can still acquire a lookup slot.
	go func() {
		req2 := httptest.NewRequest(http.MethodGet, rankedPath, nil)
		req2.RemoteAddr = "198.51.100.21:1000"
		mux.ServeHTTP(httptest.NewRecorder(), req2)
	}()
	select {
	case <-started:
	case <-time.After(2 * time.Second):
		t.Fatal("second host starved by first host's lookups")
	}
}

type blockingAccounts struct {
	started chan struct{}
	release chan struct{}
}

func (b *blockingAccounts) identify(*http.Request) string {
	b.started <- struct{}{}
	<-b.release
	return ""
}
func (*blockingAccounts) view(context.Context, string, byte) (profile, error) { return profile{}, nil }
func (*blockingAccounts) claim(context.Context, string, byte, uint64) (profile, error) {
	return profile{}, nil
}
func (*blockingAccounts) authorize(context.Context, uint64, byte, [seats]string, [seats]uint64) error {
	return nil
}

func local(t *testing.T) browser {
	ctx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
	t.Cleanup(cancel)
	// Uses Go's bundled loopback test certificate and the test server's trust store.
	s := httptest.NewTLSServer(routes(ctx))
	t.Cleanup(s.Close)
	return browser{t, ctx, s}
}

func (b browser) send(c *websocket.Conn, data []byte) {
	b.Helper()
	if err := c.Write(b.ctx, websocket.MessageBinary, data); err != nil {
		b.Fatal(err)
	}
}
func (b browser) connect(layout byte) *websocket.Conn {
	b.Helper()
	c, _, err := websocket.Dial(b.ctx, strings.Replace(b.s.URL, "https:", "wss:", 1)+playPath,
		&websocket.DialOptions{HTTPClient: b.s.Client()})
	if err != nil {
		b.Fatal(err)
	}
	b.Cleanup(func() { c.CloseNow() })
	b.send(c, []byte{'S', 'S', protocolVersion, layout})
	return c
}

func (b browser) expect(c *websocket.Conn, data ...byte) {
	b.Helper()
	k, got, err := c.Read(b.ctx)
	if err != nil || k != websocket.MessageBinary || !bytes.Equal(got, data) {
		b.Fatalf("got %d bytes, expected %d (%v)", len(got), len(data), err)
	}
}
func (b browser) closed(c *websocket.Conn, code websocket.StatusCode) {
	b.Helper()
	_, _, err := c.Read(b.ctx)
	if websocket.CloseStatus(err) != code {
		b.Fatalf("expected close %d, got %v", code, err)
	}
}
func (b browser) fill(a *websocket.Conn, layout byte) (*websocket.Conn, *websocket.Conn, *websocket.Conn) {
	second := b.connect(layout)
	b.expect(a, 'W', 2)
	b.expect(second, 'W', 2)
	third := b.connect(layout)
	for _, c := range []*websocket.Conn{a, second, third} {
		b.expect(c, 'W', 3)
	}
	fourth := b.connect(layout)
	b.expect(a, 'S', 1)
	b.expect(second, 'S', 2)
	b.expect(third, 'S', 3)
	b.expect(fourth, 'S', 4)
	return second, third, fourth
}

func TestMatchAndReplay(t *testing.T) {
	b := local(t)
	a := b.connect(0)
	b.expect(a, 'W', 1)
	other := b.connect(1)
	b.expect(other, 'W', 1)
	stale := b.connect(0)
	b.expect(a, 'W', 2)
	b.expect(stale, 'W', 2)
	stale.CloseNow()
	b.expect(a, 'W', 1)
	second, third, fourth := b.fill(a, 0)
	b.closed(b.connect(1), websocket.StatusTryAgainLater)
	for i, c := range []*websocket.Conn{second, third, fourth} {
		move := make([]byte, moveBytes)
		move[0] = byte(i + 2)
		b.send(c, move)
		b.expect(a, move...)
		pose := make([]byte, snapshotBytes)
		pose[roleOffset] = byte(i + 2)
		b.send(a, pose)
		b.expect(c, pose...)
	}
	third.CloseNow()
	b.closed(second, websocket.StatusNormalClosure)
	b.closed(fourth, websocket.StatusNormalClosure)
	b.closed(a, websocket.StatusNormalClosure)
	b.fill(other, 1)
}

func TestOnlyYourSeatCanMove(t *testing.T) {
	b := local(t)
	b.closed(b.connect(tableCount), websocket.StatusPolicyViolation)
	b.closed(b.connect(randomTable), websocket.StatusPolicyViolation)
	premature := b.connect(0)
	b.expect(premature, 'W', 1)
	b.send(premature, make([]byte, moveBytes))
	b.closed(premature, websocket.StatusPolicyViolation)
	host := b.connect(1)
	b.expect(host, 'W', 1)
	second, third, fourth := b.fill(host, 1)
	bad := make([]byte, moveBytes)
	bad[0] = 3
	b.send(second, bad)
	b.closed(second, websocket.StatusPolicyViolation)
	b.closed(host, websocket.StatusNormalClosure)
	b.closed(third, websocket.StatusNormalClosure)
	b.closed(fourth, websocket.StatusNormalClosure)
}

func TestBoundedTraffic(t *testing.T) {
	// One minute at 18 Hz and three snapshots per tick stays inside the budget.
	now := time.Now()
	p := player{seat: 1}
	for i := 0; i < 60*18; i++ {
		if !p.spend((seats-1)*snapshotBytes, now) {
			t.Fatal("normal table was throttled")
		}
		now = now.Add(time.Second / 18)
	}
	if p.spend(frameBudget, now) {
		t.Fatal("unbounded burst")
	}
	var f floor
	for i := 0; i < seats; i++ {
		f.join(&player{out: make(chan []byte, 4)}, 0)
	}
	x := make([]byte, snapshotBytes)
	x[roleOffset] = seats + 1
	if f.forward(f.table[0], x) || f.forward(f.table[0], x[:40]) {
		t.Fatal("misrouted snapshot")
	}
	x[roleOffset] = 2
	for i := 0; i < 4; i++ {
		if !f.forward(f.table[0], x) {
			t.Fatal("blocked guest penalized the host")
		}
	}
	if len(f.table[1].out) != cap(f.table[1].out) {
		t.Fatal("slow guest not saturated")
	}
	other := f.table[2]
	for len(other.out) != 0 {
		<-other.out
	}
	y := bytes.Clone(x)
	y[roleOffset] = 3
	if !f.forward(f.table[0], y) || len(other.out) != 1 || !bytes.Equal(<-other.out, y) {
		t.Fatal("blocked guest interrupted other guests")
	}
	<-f.table[1].out
	before := f.bytes
	if !f.forward(f.table[0], x) || f.bytes != before+snapshotBytes {
		t.Fatal("guest never caught up")
	}
}
