package main

import (
	"context"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestPot(t *testing.T) {
	ordered := [seats]uint32{8, 5, 4, 1}
	if prizes(1, 5, ordered, 0) != [seats]int64{10, 6, 4, 0} || prizes(1, 5, ordered, 1) != [seats]int64{0, 10, 6, 4} {
		t.Fatal("wrong rewards for a decisive finish")
	}
	scores := [seats]uint32{6, 1, 1, 4}
	for _, tc := range []struct {
		lost byte
		want [seats]int64
	}{
		{0, [seats]int64{10, 2, 2, 6}}, {1, [seats]int64{0, 5, 5, 10}},
		{3, [seats]int64{0, 0, 8, 12}}, {7, [seats]int64{0, 0, 0, 20}},
	} {
		if got := prizes(1, 5, scores, tc.lost); got != tc.want {
			t.Fatalf("lost %d: %v", tc.lost, got)
		}
	}
	if prizes(1, 5, [seats]uint32{}, 0) != [seats]int64{5, 5, 5, 5} {
		t.Fatal("four-way split")
	}
	if prizes(1, 5, [seats]uint32{}, 1) == prizes(2, 5, [seats]uint32{}, 1) {
		t.Fatal("unfair rounding")
	}
	for lost := byte(0); lost < 15; lost++ {
		for fee := int64(1); fee <= 13; fee++ {
			var total int64
			for i, p := range prizes(32, fee, scores, lost) {
				if p < 0 || (lost&(1<<i) != 0 && p != 0) {
					t.Fatal("ineligible payout")
				}
				total += p
			}
			if total != fee*seats {
				t.Fatal("pot not conserved")
			}
		}
	}
}

func TestTimeoutReceipts(t *testing.T) {
	a := testHouse(t, demoRules)
	ids, offers := group(t, a)
	s := a.book
	id, _ := s.allocate()
	if err := a.authorize(context.Background(), id, 0, ids, offers); err != nil {
		t.Fatal(err)
	}
	score := result{ids, [seats]uint32{6, 1, 1, 4}}
	concurrent(t, 24, func() error { _, err := s.settle(id, score, 1); return err })
	if _, err := s.record(id, score); err == nil {
		t.Fatal("conflicting timeout accepted")
	}
	if err := s.cancel(id); err != nil {
		t.Fatal(err)
	}
	balances(t, s, ids, [seats]int64{5, 10, 10, 15})
	saved := reopen(t, filepath.Dir(s.path), demoRules)
	entry, err := saved.book.settle(id, score, 1)
	if err != nil || entry.Result != score || entry.Forfeits != 1 || entry.After[0].MMR >= 1500 || entry.After[3].MMR <= 1500 || entry.After[1].MMR != entry.After[2].MMR {
		t.Fatal("forfeiter rank or preserved scores")
	}
	for _, p := range entry.After {
		if p.Played != 1 {
			t.Fatal("placement counted incorrectly")
		}
	}
	balances(t, saved.book, ids, [seats]int64{5, 10, 10, 15})
	// An altered receipt cannot be used to silently mint extra tokens.
	entry.Awards[0]++
	saved.book.Receipts[id] = entry
	if saved.book.Ledger.consistent(saved.book.season) {
		t.Fatal("bad receipt accepted")
	}
}

func TestRankedReauthenticationAndTimeout(t *testing.T) {
	worker := os.Getenv("SHARDS_REFEREE")
	if worker == "" {
		t.Skip("set SHARDS_REFEREE")
	}
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	a := testHouse(t, demoRules)
	l := newLeague(ctx, a, a.book, worker)
	if l.grace != 120*time.Second {
		t.Fatal("wrong production grace")
	}
	l.tick = 5 * time.Millisecond
	router := tableRoutes(ctx, &floor{}, l)
	h := httptest.NewServer(router)
	defer h.Close()
	s := &arena{T: t, ctx: ctx, l: l}
	var ids [seats]string
	for i, name := range []string{"ada", "ben", "cam", "dee"} {
		id, auth := fixtureUser(t, a, name)
		ids[i] = id
		s.urls[i] = strings.Replace(h.URL, "http:", "ws:", 1) + playPath
		s.sessions[i] = auth.Session
		s.offers[i] = a.quote(a.book.Ledger.Players[id], 0)
	}
	device := rememberUser(t, a, "login", loginRequest{Name: "ben", Password: "isolated test input ben"}, 200)
	s.sessions[1] = device.Session
	c, id := s.seat(0)
	c[1].CloseNow()
	s.until(c[0], 'P')
	login := accountRequest(t, router, "login", device.Device, nil, 200)
	if login.Active == nil || login.Active.Role != 2 || login.Active.Match != id || login.Active.Layout != 0 {
		t.Fatal("no original seat after login")
	}
	if l.seatFor("other") != nil {
		t.Fatal("another account saw table")
	}
	s.sessions[1] = login.Session
	c[1] = s.open(1, 'U', 0, id)
	if s.until(c[1], 'S')[1] != 2 || s.until(c[0], 'P')[1] != 0 {
		t.Fatal("wrong seat")
	}
	balances(t, a.book, ids, [seats]int64{5, 5, 5, 5})
	c[1].CloseNow()
	if s.until(c[0], 'P')[1] != 1 {
		t.Fatal("missing pause")
	}
	l.mu.Lock()
	l.active.missingSince[1] = time.Now().Add(-l.grace)
	l.mu.Unlock()
	for _, seat := range []int{0, 2, 3} {
		msg := s.until(c[seat], 'T')
		if len(msg) != 18 || msg[13] != 2 || le.Uint32(msg[9:]) != 1 || le.Uint32(msg[14:]) != uint32(a.book.Receipts[id].Awards[seat]) {
			t.Fatal("wrong prize receipt")
		}
		if b := s.read(c[seat]); len(b) != snapshotBytes || b[28] != 7 {
			t.Fatal("no terminal frame")
		}
	}
	if l.seatFor(ids[1]) != nil || s.read(s.open(1, 'U', 0, id))[0] != 'X' {
		t.Fatal("expired game resumed")
	}
	// Nobody shot yet. Three connected players tie above the absent player.
	want := prizes(id, 5, [seats]uint32{}, 2)
	for i := range want {
		want[i] += 5
	}
	balances(t, a.book, ids, want)
}
