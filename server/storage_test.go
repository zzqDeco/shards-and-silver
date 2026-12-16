package main

import (
	"errors"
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
	err = s.commitWithSync(next, func(*os.File) error { return failure })
	if err != failure || s.failed != failure || s.Next != next.Next {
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
