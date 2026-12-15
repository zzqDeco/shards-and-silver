package main

import (
	"math"
	"path/filepath"
	"sync"
	"testing"
	"time"
)

func TestPlacementAndConfidence(t *testing.T) {
	now := time.Unix(1000000, 0).UTC()
	var r rating
	r.MMR, r.RD = 1500, 200
	rookie := r
	for i := 1; i <= 60; i++ {
		before := r
		r = rerate([3]rating{r, r, r}, [3]uint32{9, 6, 3}, 0, now)
		if !(r.MMR > before.MMR && r.RD <= before.RD && r.RD >= 50 && int(r.Played) == i) {
			t.Fatal(i, r)
		}
		if i < 5 && r.LP != 0 {
			t.Fatal("early placement")
		}
		if i == 5 && (r.LP == 0 || r.LP != uint32(math.Round(target(r.MMR-r.RD/2)))) {
			t.Fatal("placement", r)
		}
		if i > 5 && (r.LP <= before.LP || r.LP > before.LP+40) {
			t.Fatal("LP", r)
		}
		if i <= 5 || i == 60 {
			t.Logf("win %d MMR %.2f RD %.2f LP %d", i, r.MMR, r.RD, r.LP)
		}
	}
	if r.RD != 50 || r.deviation(now.Add(30*day)) <= r.RD || r.deviation(now.Add(300*day)) != 200 {
		t.Fatal("uncertainty", r)
	}
	stable := r
	stable.MMR = rookie.MMR
	shift := func(a, b rating) float64 { return rerate([3]rating{a, b, b}, [3]uint32{8, 7, 3}, 0, now).MMR - a.MMR }
	if shift(rookie, stable) <= shift(stable, stable) || shift(stable, rookie) >= shift(stable, stable) {
		t.Fatal("confidence ignored")
	}
}

func TestStrengthTiesAndLP(t *testing.T) {
	now := time.Now().UTC()
	base := rating{publicRank{600, 20}, 1500, 65, now}
	run := func(self rating, opp float64, scores [3]uint32) rating {
		other := base
		other.MMR = opp
		return rerate([3]rating{self, other, other}, scores, 0, now)
	}
	for _, scores := range [][3]uint32{{9, 6, 3}, {6, 9, 3}, {3, 9, 6}, {7, 7, 4}, {5, 5, 8}} {
		weak, even, strong := run(base, 1300, scores), run(base, 1500, scores), run(base, 1700, scores)
		t.Logf("%v vs 1300/1500/1700: MMR %+.2f/%+.2f/%+.2f LP %+d/%+d/%+d", scores, weak.MMR-1500, even.MMR-1500, strong.MMR-1500, int(weak.LP)-600, int(even.LP)-600, int(strong.LP)-600)
		if weak.MMR >= even.MMR || even.MMR >= strong.MMR || weak.LP >= even.LP || even.LP >= strong.LP {
			t.Fatal("strength ignored", scores)
		}
	}
	if run(base, 1200, [3]uint32{6, 6, 6}) != base {
		t.Fatal("uncontested draw")
	}
	for _, lp := range []uint32{0, 99, 299, 599, 899, 1199, 1499, 1500, 1800} {
		a := base
		a.LP = lp
		up := run(a, 1500, [3]uint32{9, 6, 3})
		down := run(a, 1500, [3]uint32{3, 9, 6})
		if up.LP <= lp || (lp > 0 && down.LP >= lp) || (lp == 0 && down.LP != 0) {
			t.Fatal(lp, up, down)
		}
		if lp < 588 && (up.LP-lp <= 24 || lp-down.LP >= 24) || lp > 612 && (up.LP-lp >= 24 || lp-down.LP <= 24) {
			t.Fatal("catch-up", lp)
		}
	}
	tied := run(base, 1500, [3]uint32{7, 7, 4})
	if tied.LP != 612 || tied != run(base, 1500, [3]uint32{8, 2, 8}) {
		t.Fatal("ties or seat bias")
	}
}

func TestSearchWindow(t *testing.T) {
	now := time.Now()
	makePlayer := func(skill float64) *player { return &player{queued: now, skill: skill} }
	a, b, c, d, e := makePlayer(1700), makePlayer(1500), makePlayer(1540), makePlayer(1590), makePlayer(1550)
	trio := selectTrio([]*player{a, b, c, d, e}, now)
	if trio != [3]*player{b, c, e} {
		t.Fatal("incompatible player blocked a closer trio")
	}
	line := []*player{a, b, c}
	if selectTrio(line, now.Add(29*time.Second))[0] != nil || selectTrio(line, now.Add(30*time.Second))[0] != a {
		t.Fatal("expansion")
	}
	c.queued = now.Add(time.Minute)
	if selectTrio(line, c.queued)[0] != nil {
		t.Fatal("a new player should not inherit other players' wait")
	}
	a.skill = 1851
	if selectTrio(line, now.Add(time.Hour))[0] != nil {
		t.Fatal("gap cap")
	}
}

func TestRecordOnce(t *testing.T) {
	p := filepath.Join(t.TempDir(), "season.json")
	s, err := loadStandings(p)
	if err != nil {
		t.Fatal(err)
	}
	r := result{[3]string{"a", "b", "c"}, [3]uint32{8, 7, 3}}
	id, err := s.allocate()
	if err != nil {
		t.Fatal(err)
	}
	bad := r
	bad.Scores[2] = 4
	if _, err = s.record(id, bad); err == nil {
		t.Fatal("invalid total")
	}
	bad = r
	bad.Players[2] = "a"
	if _, err = s.record(id, bad); err == nil {
		t.Fatal("invalid roster")
	}
	var group sync.WaitGroup
	for range 12 {
		group.Add(1)
		go func() {
			defer group.Done()
			if _, e := s.record(id, r); e != nil {
				t.Error(e)
			}
		}()
	}
	group.Wait()
	reloaded, err := loadStandings(p)
	if err != nil {
		t.Fatal(err)
	}
	saved, err := reloaded.record(id, r)
	if err != nil || saved != s.Receipts[id] || saved.After[0].Played != 1 || reloaded.lookup("a") != saved.After[0] {
		t.Fatal("duplicate", err)
	}
	r.Scores[2]--
	if _, err = reloaded.record(id, r); err == nil {
		t.Fatal("conflict accepted")
	}
}
