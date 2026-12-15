package main

import (
	"bytes"
	"context"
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
	b.send(c, []byte{'S', 'S', 10, layout})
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
func (b browser) fill(a *websocket.Conn, layout byte) (*websocket.Conn, *websocket.Conn) {
	second := b.connect(layout)
	b.expect(a, 'W', 2)
	b.expect(second, 'W', 2)
	third := b.connect(layout)
	b.expect(a, 'S', 1)
	b.expect(second, 'S', 2)
	b.expect(third, 'S', 3)
	return second, third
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
	second, third := b.fill(a, 0)
	b.closed(b.connect(1), websocket.StatusTryAgainLater)
	for i, c := range []*websocket.Conn{second, third} {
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
	b.closed(a, websocket.StatusNormalClosure)
	b.fill(other, 1)
}

func TestOnlyYourSeatCanMove(t *testing.T) {
	b := local(t)
	b.closed(b.connect(2), websocket.StatusPolicyViolation)
	premature := b.connect(0)
	b.expect(premature, 'W', 1)
	b.send(premature, make([]byte, moveBytes))
	b.closed(premature, websocket.StatusPolicyViolation)
	host := b.connect(1)
	b.expect(host, 'W', 1)
	second, third := b.fill(host, 1)
	bad := make([]byte, moveBytes)
	bad[0] = 3
	b.send(second, bad)
	b.closed(second, websocket.StatusPolicyViolation)
	b.closed(host, websocket.StatusNormalClosure)
	b.closed(third, websocket.StatusNormalClosure)
}

func TestBoundedTraffic(t *testing.T) {
	// One minute at 30 Hz and two snapshots per tick stays inside the budget.
	now := time.Now()
	p := player{seat: 1}
	for i := 0; i < 1800; i++ {
		if !p.spend(2*snapshotBytes, now) {
			t.Fatal("normal table was throttled")
		}
		now = now.Add(time.Second / 30)
	}
	if p.spend(frameBudget, now) {
		t.Fatal("unbounded burst")
	}
	var f floor
	for i := 0; i < 3; i++ {
		f.join(&player{out: make(chan []byte, 4)}, 0)
	}
	x := make([]byte, snapshotBytes)
	x[roleOffset] = 4
	if f.forward(f.table[0], x) || f.forward(f.table[0], x[:40]) {
		t.Fatal("misrouted snapshot")
	}
	x[roleOffset] = 2
	for i := 0; i < 4; i++ {
		if !f.forward(f.table[0], x) {
			return
		}
	}
	t.Fatal("slow reader did not end match")
}
