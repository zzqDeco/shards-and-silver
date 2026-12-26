package main

import (
	"bytes"
	"context"
	"errors"
	"os"
	"path/filepath"
	"sync"
	"testing"
	"time"
)

func fillHistory(v *ledger, n int) {
	if _, ok := v.Players["a"]; !ok {
		v.Players["a"] = wallet{ID: "a", Name: "a"}
		v.post("a", "welcome", 0, 1, time.Unix(0, 0))
	}
	for i := 1; i <= n; i++ {
		v.post("a", "daily", v.Players["a"].Claimed+1, 1, time.Unix(int64(i), 0))
	}
}

func TestJournalRollover(t *testing.T) {
	b := testHouse(t, demoRules).book
	for _, count := range []int{pageSize - 1, pageSize, pageSize + 1, 3*pageSize + 7} {
		v := b.Ledger.clone()
		have := len(b.Pages)*pageSize + len(v.Journal)
		if have == 0 {
			have = 1
		}
		fillHistory(v, count-have)
		if _, err := b.commitLedger(v); err != nil {
			t.Fatal(err)
		}
		var err error
		b, err = loadStandings(b.path)
		if err != nil {
			t.Fatal(err)
		}
		if len(b.Pages) != count/pageSize || len(b.Ledger.Journal) != count%pageSize || b.Ledger.Players["a"].Balance != int64(count) {
			t.Fatal("incorrect page or tail", count)
		}
	}
	// A manifest with an authentic checksum but reversed pages must fail
	// reconciliation of the daily claims.
	b.Pages[0], b.Pages[1] = b.Pages[1], b.Pages[0]
	reversed, err := encodeSeason(b.season)
	if err != nil {
		t.Fatal(err)
	}
	if _, err = decodeSnapshot(reversed, b.path, false); !errors.Is(err, errDamaged) {
		t.Fatal("accepted reordered history")
	}
	name := pagePath(b.path, b.Pages[0])
	original, err := os.ReadFile(name)
	if err != nil {
		t.Fatal(err)
	}
	if err = os.WriteFile(name, []byte("[]"), 0600); err != nil {
		t.Fatal(err)
	}
	if _, err = loadStandings(b.path); err == nil {
		t.Fatal("accepted damaged page")
	}
	if err = os.Remove(name); err != nil {
		t.Fatal(err)
	}
	if _, err = loadStandings(b.path); err == nil {
		t.Fatal("accepted missing page")
	}
	other := filepath.Join(t.TempDir(), "elsewhere")
	if err = os.WriteFile(other, original, 0600); err != nil {
		t.Fatal(err)
	}
	if err = os.Symlink(other, name); err != nil {
		t.Fatal(err)
	}
	if err = stateTask(filepath.Dir(b.path), "backup", filepath.Join(t.TempDir(), "out")); err == nil {
		t.Fatal("followed page link")
	}
}

func TestJournalCrashBoundaries(t *testing.T) {
	b := testHouse(t, demoRules).book
	next := b.season
	next.Ledger = b.Ledger.clone()
	fillHistory(next.Ledger, pageSize-1)
	fail := errors.New("simulated sync failure")
	if published, err := b.commitWithSync(next, func(*os.File) error { return fail }); published || err != fail || b.failed != fail || !b.failedAtomic.Load() || len(b.Pages) != 0 || len(b.Ledger.Players) != 0 {
		t.Fatal("published a failed page")
	}
	// The page was linked before its sync. Retrying from the untouched
	// manifest verifies the orphan and syncs it again before publication.
	retry, err := loadStandings(b.path)
	if err != nil || len(retry.Ledger.Players) != 0 {
		t.Fatal("old manifest was lost", err)
	}
	syncs := 0
	published, err := retry.commitWithSync(next, func(*os.File) error {
		syncs++
		if syncs == 2 {
			return fail
		}
		return nil
	})
	if !published || err != fail || retry.failed != fail || !retry.failedAtomic.Load() || len(retry.Pages) != 1 || len(retry.Ledger.Journal) != 0 {
		t.Fatal("manifest and memory diverged")
	}
	reloaded, err := loadStandings(b.path)
	if err != nil || reloaded.Ledger.Players["a"].Balance != pageSize {
		t.Fatal("lost published postings", err)
	}
}

func TestPortableJournalWithPendingEntry(t *testing.T) {
	a := testHouse(t, demoRules)
	b := a.book
	ids, offers := group(t, a)
	v := b.Ledger.clone()
	fillHistory(v, pageSize-len(v.Journal)-3)
	if _, err := b.commitLedger(v); err != nil {
		t.Fatal(err)
	}
	entry, err := b.allocate()
	if err != nil || a.authorize(context.Background(), entry, 0, ids, offers) != nil {
		t.Fatal("hold")
	}
	if len(b.Pages) != 1 || len(b.Ledger.Journal) != 2 {
		t.Fatal("admission did not cross page")
	}
	backup := filepath.Join(t.TempDir(), "standalone")
	if err = stateTask(filepath.Dir(b.path), "backup", backup); err != nil {
		t.Fatal(err)
	}
	raw, err := os.ReadFile(backup)
	if err != nil || !bytes.HasPrefix(raw, []byte(`{"Version":3,`)) {
		t.Fatal("not a portable snapshot")
	}
	if err = os.Remove(pagePath(b.path, b.Pages[0])); err != nil {
		t.Fatal(err)
	}
	dst := t.TempDir()
	if err = stateTask(dst, "restore", backup); err != nil {
		t.Fatal(err)
	}
	for range 2 {
		recovered := reopen(t, dst, demoRules).book
		if recovered.Ledger.Admissions[entry].Status != "refunded" || len(recovered.Pages) != 1 || len(recovered.Ledger.Journal) != 2+seats {
			t.Fatal("refund count changed")
		}
		for _, id := range ids {
			if recovered.Ledger.Players[id].Balance != demoRules.Initial {
				t.Fatal("wrong balance")
			}
		}
	}
}

func TestJournalOnlineBackup(t *testing.T) {
	b := testHouse(t, demoRules).book
	v := b.Ledger.clone()
	fillHistory(v, pageSize-2)
	if _, err := b.commitLedger(v); err != nil {
		t.Fatal(err)
	}
	dir, backups := filepath.Dir(b.path), t.TempDir()
	var wg sync.WaitGroup
	for _, name := range []string{"one", "two", "three"} {
		wg.Add(1)
		go func() {
			defer wg.Done()
			dst := filepath.Join(backups, name)
			if err := stateTask(dir, "backup", dst); err != nil {
				t.Error(err)
				return
			}
			c, err := loadStandings(dst)
			if err != nil || len(c.Pages) != 0 || c.Ledger.Players["a"].Balance != int64(len(c.Ledger.Journal)) {
				t.Error("torn backup", err)
			}
		}()
	}
	v = b.Ledger.clone()
	fillHistory(v, 4)
	if _, err := b.commitLedger(v); err != nil {
		t.Error(err)
	}
	wg.Wait()
}
