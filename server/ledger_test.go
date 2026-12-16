package main

import (
	"context"
	"crypto/sha256"
	"encoding/json"
	"os"
	"path/filepath"
	"sync"
	"testing"
	"time"
)

func concurrent(t *testing.T, n int, fn func() error) {
	t.Helper()
	var g sync.WaitGroup
	for range n {
		g.Add(1)
		go func() {
			defer g.Done()
			if err := fn(); err != nil {
				t.Error(err)
			}
		}()
	}
	g.Wait()
}

func TestDailyRollover(t *testing.T) {
	a := testHouse(t, demoRules)
	now := time.Date(2026, 12, 15, 19, 59, 59, 0, time.UTC)
	a.now = func() time.Time { return now }
	user, _ := fixtureUser(t, a, "first")
	ctx := context.Background()
	prev, _ := a.view(ctx, user, 0)
	concurrent(t, 48, func() error { _, err := a.claim(ctx, user, 0, prev.period); return err })
	if b := a.book.Ledger.Players[user].Balance; b != 40 || len(a.book.Ledger.Journal) != 2 {
		t.Fatal("multiple grants", b)
	}
	now = now.Add(time.Second)
	today, _ := a.view(ctx, user, 0)
	if today.claimed || today.period != prev.period+1 {
		t.Fatal("04:00 UTC+8 boundary")
	}
	if _, err := a.claim(ctx, user, 0, prev.period); err == nil {
		t.Fatal("old day accepted")
	}
	v, err := a.claim(ctx, user, 1, today.period)
	if err != nil || v.balance != "70" {
		t.Fatal("missing new grant")
	}
	now = now.Add(-time.Minute)
	if _, err := a.claim(ctx, user, 1, prev.period); err == nil {
		t.Fatal("clock rollback")
	}
}

func group(t *testing.T, a *house) ([seats]string, [seats]uint64) {
	t.Helper()
	var ids [seats]string
	var offers [seats]uint64
	for i, name := range []string{"one", "two", "three", "four"} {
		id, _ := fixtureUser(t, a, name)
		ids[i] = id
		offers[i] = a.quote(a.book.Ledger.Players[id], 0)
	}
	return ids, offers
}
func balances(t *testing.T, s *standings, ids [seats]string, want [seats]int64) {
	t.Helper()
	s.mu.Lock()
	defer s.mu.Unlock()
	for i, id := range ids {
		if got := s.Ledger.Players[id].Balance; got != want[i] {
			t.Fatalf("balance %d = %d want %d", i, got, want[i])
		}
	}
	if !s.Ledger.consistent(s.season) {
		t.Fatal("ledger did not reconcile")
	}
}

func TestAtomicEntrySettlement(t *testing.T) {
	a := testHouse(t, tokenRules{0, 15, 5, 4})
	s, ctx := a.book, context.Background()
	ids, offers := group(t, a)
	day := a.rules.period(a.now())
	for _, id := range ids[:3] {
		if _, err := a.claim(ctx, id, 0, day); err != nil {
			t.Fatal(err)
		}
	}
	match, err := s.allocate()
	if err != nil {
		t.Fatal(err)
	}
	reserve := func() error { return a.authorize(ctx, match, 0, ids, offers) }
	if reserve() == nil {
		t.Fatal("admitted without funds")
	}
	balances(t, s, ids, [seats]int64{15, 15, 15, 0})
	if _, err = a.claim(ctx, ids[3], 1, day); err != nil {
		t.Fatal(err)
	}
	a.rules.Entry++
	if reserve() == nil {
		t.Fatal("price change without confirmation")
	}
	a.rules.Entry--
	concurrent(t, 24, reserve)
	balances(t, s, ids, [seats]int64{10, 10, 10, 10})
	concurrent(t, 24, func() error { return s.cancel(match) })
	if reserve() == nil {
		t.Fatal("re-admitted cancelled match")
	}
	balances(t, s, ids, [seats]int64{15, 15, 15, 15})
	match, err = s.allocate()
	if err != nil || reserve() != nil {
		t.Fatal("admission")
	}
	draw := result{ids, [seats]uint32{4, 4, 4, 4}}
	if _, err := s.record(match, draw); err != nil {
		t.Fatal(err)
	}
	balances(t, s, ids, [seats]int64{15, 15, 15, 15})
	if s.lookup(ids[0]).Played != 0 {
		t.Fatal("draw used placement")
	}
	match, err = s.allocate()
	if err != nil || reserve() != nil {
		t.Fatal("admission")
	}
	win := result{ids, [seats]uint32{10, 7, 1}}
	concurrent(t, 24, func() error { _, err := s.record(match, win); return err })
	if err := s.cancel(match); err != nil {
		t.Fatal(err)
	}
	balances(t, s, ids, [seats]int64{20, 16, 14, 10})
	if s.lookup(ids[0]).Played != 1 || len(s.Ledger.Journal) != 7*seats+3 {
		t.Fatal("duplicate result or token posting")
	}
	restarted := reopen(t, filepath.Dir(s.path), a.rules)
	if _, err := restarted.book.record(match, win); err != nil {
		t.Fatal(err)
	}
	balances(t, restarted.book, ids, [seats]int64{20, 16, 14, 10})
}

func TestBackupRecovery(t *testing.T) {
	a := testHouse(t, demoRules)
	s := a.book
	dir := filepath.Dir(s.path)
	ids, offers := group(t, a)
	ctx := context.Background()
	v, _ := a.view(ctx, ids[0], 0)
	if _, err := a.claim(ctx, ids[0], 0, v.period); err != nil {
		t.Fatal(err)
	}
	for i := range 2 {
		id, err := s.allocate()
		if err != nil || a.authorize(ctx, id, 0, ids, offers) != nil {
			t.Fatal("entry")
		}
		if i == 0 {
			if _, err := s.record(id, result{ids, [seats]uint32{8, 6, 4}}); err != nil {
				t.Fatal(err)
			}
		}
	}
	backup := filepath.Join(t.TempDir(), "private.snapshot")
	if err := stateTask(dir, "backup", backup); err != nil {
		t.Fatal(err)
	}
	if stateTask(dir, "init", "") == nil || stateTask(dir, "backup", backup) == nil || stateTask(dir, "restore", backup) == nil {
		t.Fatal("existing data overwritten")
	}
	info, err := os.Stat(backup)
	if err != nil || info.Mode().Perm()&0077 != 0 {
		t.Fatal("backup is not private")
	}
	cold := t.TempDir()
	if err := stateTask(cold, "restore", backup); err != nil {
		t.Fatal(err)
	}
	policy := demoRules
	policy.Entry = 12
	for range 2 {
		restored := reopen(t, cold, policy)
		balances(t, restored.book, ids, [seats]int64{45, 11, 9, 5})
		after, err := restored.claim(ctx, ids[0], 0, v.period)
		if err != nil || after.balance != "45" || restored.book.lookup(ids[0]) != s.lookup(ids[0]) || restored.book.Next != 2 {
			t.Fatal("lost claim, rating or sequence")
		}
		res := accountRequest(t, handler(restored), "login", "", loginRequest{Name: "one", Password: "isolated test input one"}, 200)
		if subject(restored, res.Session) != ids[0] {
			t.Fatal("identity changed after restore")
		}
	}
	corrupted, err := os.ReadFile(backup)
	if err != nil {
		t.Fatal(err)
	}
	corrupted[len(corrupted)/2] ^= 1
	bad := filepath.Join(t.TempDir(), "bad")
	if err := os.WriteFile(bad, corrupted, 0600); err != nil {
		t.Fatal(err)
	}
	if stateTask(t.TempDir(), "restore", bad) == nil {
		t.Fatal("restored corrupt backup")
	}
}

func TestFailedSettlementRecovery(t *testing.T) {
	a := testHouse(t, demoRules)
	ids, offers := group(t, a)
	s := a.book
	dir := filepath.Dir(s.path)
	id, _ := s.allocate()
	if err := a.authorize(context.Background(), id, 0, ids, offers); err != nil {
		t.Fatal(err)
	}
	s.path = filepath.Join(dir, "missing", "state")
	if _, err := s.record(id, result{ids, [seats]uint32{9, 6, 3}}); err == nil || s.failed == nil || s.lookup(ids[0]).Played != 0 {
		t.Fatal("failed settlement exposed")
	}
	if s.cancel(id) == nil {
		t.Fatal("reported refund without storage")
	}
	recovered := reopen(t, dir, demoRules)
	balances(t, recovered.book, ids, [seats]int64{10, 10, 10, 10})
	if len(recovered.book.Receipts) != 0 {
		t.Fatal("interrupted settlement")
	}
}

func TestRefundAndResultRace(t *testing.T) {
	a := testHouse(t, demoRules)
	ids, offers := group(t, a)
	s := a.book
	id, _ := s.allocate()
	if err := a.authorize(context.Background(), id, 0, ids, offers); err != nil {
		t.Fatal(err)
	}
	start := make(chan struct{})
	done := make(chan error)
	go func() { <-start; done <- s.cancel(id) }()
	close(start)
	_, err := s.record(id, result{ids, [seats]uint32{9, 6, 3}})
	if e := <-done; e != nil {
		t.Fatal(e)
	}
	if err == nil {
		balances(t, s, ids, [seats]int64{15, 11, 9, 5})
		if s.lookup(ids[0]).Played != 1 {
			t.Fatal("missing paid result")
		}
	} else {
		balances(t, s, ids, [seats]int64{10, 10, 10, 10})
		if err != errAdmission || s.lookup(ids[0]).Played != 0 {
			t.Fatal("refunded result")
		}
	}
}

// Old snapshots contain arrays of exactly three entries. Recover a real
// three-seat charge, an interrupted hold, then a new four-seat game.
func TestLegacyRoster(t *testing.T) {
	names := [3]string{"oak", "ash", "elm"}
	v := newLedger()
	now := time.Now().UTC()
	ranks := map[string]rating{}
	for _, id := range names {
		ranks[id] = rating{MMR: 1500, RD: 200}
		v.Players[id] = wallet{ID: id, Name: id}
		v.post(id, "welcome", 0, 15, now)
		v.post(id, "hold", 1, -5, now)
		v.post(id, "hold", 2, -5, now)
	}
	data, err := json.Marshal(map[string]any{
		"Next": 2, "Ratings": ranks,
		"Receipts": map[string]any{"1": map[string]any{
			"Result": map[string]any{"Players": names, "Scores": [3]int{8, 6, 4}},
			"Before": [3]rating{}, "After": [3]rating{},
		}},
		"Ledger": map[string]any{"Players": v.Players, "Journal": v.Journal,
			"Admissions": map[string]any{
				"1": map[string]any{"Players": names, "Price": 5, "Status": "spent"},
				"2": map[string]any{"Players": names, "Price": 5, "Status": "held"},
			}},
	})
	if err != nil {
		t.Fatal(err)
	}
	snapshot, err := json.Marshal(snapshotFile{1, data, sha256.Sum256(data)})
	if err != nil {
		t.Fatal(err)
	}
	state, err := decodeSeason(snapshot)
	if err != nil {
		t.Fatal(err)
	}
	book := &standings{season: state, path: filepath.Join(t.TempDir(), "season.json")}
	if err = book.cancel(0); err != nil {
		t.Fatal(err)
	}
	if len(book.Ledger.Players) != 3 || len(book.Ledger.Journal) != 12 {
		t.Fatal("phantom refund")
	}
	for _, id := range names {
		if book.Ledger.Players[id].Balance != 10 {
			t.Fatal("bad historical balance")
		}
	}
	id, err := book.allocate()
	if err != nil || id != 3 {
		t.Fatal("allocation", err)
	}
	ids := [seats]string{"oak", "ash", "elm", "fir"}
	book.Ledger.Players["fir"] = wallet{ID: "fir", Name: "fir"}
	book.Ledger.post("fir", "welcome", 0, 10, now)
	for _, who := range ids {
		book.Ledger.post(who, "hold", id, -5, now)
	}
	book.Ledger.Admissions[id] = admission{Players: ids, Price: 5, Status: "held"}
	if _, err = book.record(id, result{ids, [seats]uint32{1, 4, 6, 7}}); err != nil {
		t.Fatal(err)
	}
	check, err := loadStandings(book.path)
	if err != nil {
		t.Fatal(err)
	}
	if check.LegacyThrough != 2 || check.Receipts[1] != state.Receipts[1] ||
		check.Receipts[3].After[3].Played != 1 || check.Ledger.Admissions[2].Status != "refunded" {
		t.Fatal("old and new games did not survive reload")
	}
}
