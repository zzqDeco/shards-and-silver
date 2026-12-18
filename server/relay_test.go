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
	_, member := fixtureUser(t, a, "waiting")
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	l := newLeague(ctx, a, a.book, "")
	now := time.Now()
	l.active = &contest{id: 12, ids: [seats]string{owner, "b", "c", "d"}}
	l.active.missingSince[0] = now
	mux := tableRoutes(ctx, &floor{}, l)
	h := httptest.NewServer(mux)
	defer func() {
		cancel()
		h.Close()
		mux.sockets.Wait()
	}()
	url := strings.Replace(h.URL, "http:", "ws:", 1)
	// Leave each upgraded socket waiting for its hello, then verify that
	// the next socket from the same class really is refused.
	fill := func(token string, slots int) {
		t.Helper()
		opt := websocket.DialOptions{HTTPHeader: http.Header{"Authorization": {"Bearer " + token}}}
		for range slots {
			conn, _, err := websocket.Dial(ctx, url+rankedPath, &opt)
			if err != nil {
				t.Fatal(err)
			}
			t.Cleanup(func() { conn.CloseNow() })
		}
		conn, resp, err := websocket.Dial(ctx, url+rankedPath, &opt)
		if err == nil {
			conn.CloseNow()
			t.Fatal("unbounded handshake slots")
		}
		if resp == nil || resp.StatusCode != http.StatusServiceUnavailable {
			t.Fatal("unexpected handshake rejection", err)
		}
	}
	fill(strings.Repeat("x", 43), visitorSlots)
	s := &arena{T: t, ctx: ctx}
	s.urls[0], s.sessions[0] = url+playPath, member.Session
	profile := s.open(0, 'P', 0, 0)
	if got := s.read(profile); got[0] != 'A' {
		t.Fatal("visitor sockets denied a signed-in player")
	}
	profile.CloseNow()
	fill(member.Session, 12)
	s.sessions[0] = seated.Session
	if got := s.read(s.open(0, 'U', 0, 12)); got[0] != 'S' || got[1] != 1 {
		t.Fatal("reserved reconnect socket unavailable")
	}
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
