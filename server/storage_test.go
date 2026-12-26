package main

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"
	"time"
)

func TestPublishedStateSurvivesDirectorySyncError(t *testing.T) {
	s, err := loadStandings(filepath.Join(t.TempDir(), "standings.json"))
	if err != nil {
		t.Fatal(err)
	}
	if _, err = s.allocate(); err != nil {
		t.Fatal(err)
	}
	next := s.season
	next.Next++
	failure := errors.New("directory sync failed")
	published, err := s.commitWithSync(next, func(*os.File) error { return failure })
	if !published || err != failure || s.failed != failure || !s.failedAtomic.Load() || s.Next != next.Next {
		t.Fatal("uncertain commit was acknowledged or lost in memory")
	}
	if _, err = s.allocate(); err != failure {
		t.Fatal("admitted another match after failed sync")
	}
	disk, err := loadStandings(s.path)
	if err != nil || disk.Next != s.Next {
		t.Fatal("published state and memory diverged", err)
	}
}

func TestHealthzLockFreeUnderStandingsLock(t *testing.T) {
	a := testHouse(t, demoRules)
	h := tableRoutes(context.Background(), &floor{}, newLeague(context.Background(), a, a.book, ""))
	// Hold book.mu to simulate an in-flight fsync; /healthz must not block.
	a.book.mu.Lock()
	defer a.book.mu.Unlock()
	check := func(want int) {
		t.Helper()
		done := make(chan int, 1)
		go func() {
			w := httptest.NewRecorder()
			h.ServeHTTP(w, httptest.NewRequest(http.MethodGet, "/healthz", nil))
			done <- w.Code
		}()
		select {
		case got := <-done:
			if got != want {
				t.Fatalf("/healthz = %d, want %d", got, want)
			}
		case <-time.After(time.Second):
			t.Fatal("/healthz blocked on standings mutex")
		}
	}
	check(http.StatusNoContent)
	a.book.setFailed(errors.New("disk fault"))
	check(http.StatusServiceUnavailable)
}

func TestLoadStandingsRejectsSymlinkAndCleansPending(t *testing.T) {
	dir := t.TempDir()
	stale := filepath.Join(dir, ".pending-leftover")
	keep := filepath.Join(dir, "keep.txt")
	pendingDir := filepath.Join(dir, ".pending-dir")
	if err := os.WriteFile(stale, []byte("partial"), 0600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(keep, []byte("ok"), 0600); err != nil {
		t.Fatal(err)
	}
	if err := os.Mkdir(pendingDir, 0700); err != nil {
		t.Fatal(err)
	}
	path := filepath.Join(dir, "standings.json")
	if _, err := loadStandings(path); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(stale); !errors.Is(err, os.ErrNotExist) {
		t.Fatal("leftover .pending-* file was not removed on empty startup")
	}
	if _, err := os.Stat(keep); err != nil {
		t.Fatal("non-pending file was removed")
	}
	if _, err := os.Stat(pendingDir); err != nil {
		t.Fatal("directory named .pending-* was removed")
	}
	if err := stateTask(dir, "init", ""); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(stale, []byte("partial2"), 0600); err != nil {
		t.Fatal(err)
	}
	if _, err := loadStandings(path); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(stale); !errors.Is(err, os.ErrNotExist) {
		t.Fatal("leftover .pending-* file was not removed on existing startup")
	}
	// Symlink and directory targets must be rejected.
	linkDir := t.TempDir()
	link := filepath.Join(linkDir, "standings.json")
	if err := os.Symlink(path, link); err != nil {
		t.Fatal(err)
	}
	if _, err := loadStandings(link); err == nil {
		t.Fatal("loadStandings followed symlink")
	}
	if _, err := loadStandings(dir); err == nil {
		t.Fatal("loadStandings accepted directory")
	}
}

func TestEastCutoffZeroPointsAndExplicitMode(t *testing.T) {
	if !validEastPoints([seats]int32{0, 0, 0, 0}, 1) || validEastPoints([seats]int32{0, 0, 0, 0}, 0) {
		t.Fatal("zero-sum cutoff should be allowed only with forfeit")
	}
	if !validEastPoints([seats]int32{-1000, 1000, 0, 0}, 1) || validEastPoints([seats]int32{-1000, 0, 0, 0}, 1) {
		t.Fatal("wrong cutoff total bounds")
	}
	a := testHouse(t, demoRules)
	ids, offers := group(t, a)
	// Riichi admission must accept [0,0,0,0] on cutoff and reject Crest settle.
	id, err := a.book.allocate()
	if err != nil || a.authorize(context.Background(), id, 2, ids, offers) != nil {
		t.Fatal("riichi hold")
	}
	if _, err := a.book.settle(id, result{ids, [seats]uint32{3, 2, 1, 0}}, 0); !errors.Is(err, errAdmission) {
		t.Fatal("crest settle accepted on riichi admission", err)
	}
	if _, err := a.book.settleEast(id, ids, [seats]int32{0, 0, 0, 0}, 1); err != nil {
		t.Fatal("zero-point riichi cutoff rejected", err)
	}
	if !a.book.Ledger.consistent(a.book.season) {
		t.Fatal("ledger inconsistent after zero-point riichi cutoff")
	}
	// Crest admission must reject settleEast.
	id2, err := a.book.allocate()
	if err != nil || a.authorize(context.Background(), id2, 0, ids, offers) != nil {
		t.Fatal("crest hold")
	}
	if _, err := a.book.settleEast(id2, ids, [seats]int32{25000, 25000, 25000, 25000}, 0); !errors.Is(err, errAdmission) {
		t.Fatal("east settle accepted on crest admission", err)
	}
}

func TestRefundedReceiptRejected(t *testing.T) {
	ids := [seats]string{"a", "b", "c", "d"}
	v := newLedger()
	now := time.Now()
	s := season{Ledger: v, Next: 1, Ratings: map[string]rating{}, Receipts: map[uint64]receipt{}}
	for _, who := range ids {
		v.Players[who] = wallet{ID: who, Name: who}
		v.post(who, "welcome", 0, 10, now)
		v.post(who, "hold", 1, -5, now)
		s.Ratings[who] = rating{}
	}
	v.Admissions[1] = admission{Players: ids, Status: "held", Price: 5}
	v.refund(1, now)
	if !v.consistent(s) {
		t.Fatal("valid refund failed")
	}
	s.Receipts[1] = receipt{Result: result{Players: ids}}
	b, err := encodeSeason(s)
	if err != nil {
		t.Fatal(err)
	}
	if _, err = decodeSeason(b); err != errDamaged {
		t.Fatal("accepted a result after refund")
	}
}

func TestJournalClonesAppendIndependently(t *testing.T) {
	v := newLedger()
	v.Journal = make([]posting, 0, 8)
	now := time.Now()
	v.post("a", "welcome", 0, 10, now)
	left, right := v.clone(), v.clone()
	if &v.Journal[0] != &left.Journal[0] || cap(left.Journal) != len(left.Journal) {
		t.Fatal("history was copied or left writable by append")
	}
	left.post("a", "daily", 1, 30, now)
	right.post("a", "daily", 2, 20, now)
	v.post("a", "daily", 3, 15, now)
	for i, book := range []*ledger{left, right, v} {
		if len(book.Journal) != 2 || book.Journal[1].Reference != uint64(i+1) {
			t.Fatal("an append modified a different snapshot")
		}
	}
}
