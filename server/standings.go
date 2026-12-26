package main

import (
	"errors"
	"maps"
	"os"
	"slices"
	"sync"
	"sync/atomic"
	"time"
)

// Ratings are standings only. They cannot be spent or converted into tokens.
type result struct {
	Players [seats]string
	Scores  [seats]uint32
}
type receipt struct {
	Points        [seats]int32 `json:",omitzero"` // signed East points; absent in Crest and older records
	Result        result
	Forfeits      byte
	Awards        [seats]int64
	Before, After [seats]rating
}
type season struct {
	Pages         [][32]byte `json:",omitempty"` // immutable prefix, oldest first
	Ledger        *ledger    `json:",omitempty"`
	Next          uint64
	LegacyThrough uint64 // last allocated ID before four-seat play
	Ratings       map[string]rating
	Receipts      map[uint64]receipt
}
type standings struct {
	mu           sync.Mutex
	path         string
	failed       error
	failedAtomic atomic.Bool
	syncDir      func(*os.File) error
	season
}

func (s *standings) setFailed(err error) {
	if err != nil {
		s.failed = err
		s.failedAtomic.Store(true)
	}
}

func (s *standings) dirSync() func(*os.File) error {
	if s.syncDir != nil {
		return s.syncDir
	}
	return (*os.File).Sync
}

func (s *standings) allocate() (uint64, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	next := s.season
	next.Next++
	if _, err := s.commit(next); err != nil {
		return 0, err
	}
	return next.Next, nil
}

func (s *standings) current(id string) rating {
	if r, ok := s.Ratings[id]; ok {
		return r
	}
	return rating{MMR: 1500, RD: 200}
}
func (s *standings) lookup(id string) rating {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.current(id)
}

func (s *standings) record(id uint64, r result) (receipt, error) {
	return s.settle(id, r, 0)
}

func (s *standings) settle(id uint64, r result, lost byte) (receipt, error) {
	entry, _, err := s.commitResult(id, r, [seats]int32{}, false, lost)
	return entry, err
}

func (s *standings) settlePublished(id uint64, r result, lost byte) (receipt, bool, error) {
	return s.commitResult(id, r, [seats]int32{}, false, lost)
}

// Compare signed points directly. Rank and prize routines use ordering only.
// Keep the original points in the receipt, including negative scores.
func eastOrder(points [seats]int32) (out [seats]uint32) {
	for i, p := range points {
		for _, q := range points {
			if p > q {
				out[i]++
			}
		}
	}
	return out
}

// At a disconnect cutoff a completed draw can still have riichi sticks on
// the table. A normal East finish always awards the entire remaining pot.
func validEastPoints(points [seats]int32, lost byte) bool {
	var total int64
	for _, score := range points {
		if score%100 != 0 {
			return false
		}
		total += int64(score)
	}
	return total == seats*25000 || (lost != 0 && total >= 0 && total < seats*25000 && total%1000 == 0)
}

func (s *standings) settleEast(id uint64, players [seats]string, points [seats]int32, lost byte) (receipt, error) {
	entry, _, err := s.settleEastPublished(id, players, points, lost)
	return entry, err
}

func (s *standings) settleEastPublished(id uint64, players [seats]string, points [seats]int32, lost byte) (receipt, bool, error) {
	if !validEastPoints(points, lost) {
		return receipt{}, false, errors.New("invalid East points")
	}
	return s.commitResult(id, result{players, eastOrder(points)}, points, true, lost)
}

func (s *standings) commitResult(id uint64, r result, points [seats]int32, isEast bool, lost byte) (receipt, bool, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if v, exists := s.Receipts[id]; exists {
		if v.Result != r || v.Forfeits != lost || v.Points != points {
			return receipt{}, false, errors.New("conflicting finish")
		}
		return v, true, nil
	}
	var total uint64
	for _, score := range r.Scores {
		total += uint64(score)
	}
	if id == 0 || id <= s.LegacyThrough || id != s.Next || total > 18 || lost >= (1<<seats)-1 {
		return receipt{}, false, errors.New("invalid finish")
	}
	entry := receipt{Result: r, Forfeits: lost, Points: points}
	order := standingsOrder(r.Scores, lost)

	for i, who := range r.Players {
		if who == "" || slices.Contains(r.Players[:i], who) {
			return receipt{}, false, errors.New("invalid roster")
		}

		entry.Before[i] = s.current(who)
	}
	now := time.Now().UTC()
	next := s.season
	if s.Ledger != nil {
		slot := s.Ledger.Admissions[id]
		if slot.Status != "held" || slot.Players != r.Players || isRiichi(slot.Layout) != isEast {
			return receipt{}, false, errAdmission
		}
		next.Ledger = s.Ledger.clone()
		entry.Awards = prizes(id, slot.Price, r.Scores, lost)
		for i, award := range entry.Awards {
			if award > 0 {
				next.Ledger.post(r.Players[i], "prize", id, award, now)
			}
		}
		slot.Status = "distributed"
		next.Ledger.Admissions[id] = slot
	}
	next.Ratings = maps.Clone(s.Ratings)
	next.Receipts = maps.Clone(s.Receipts)
	for i, who := range r.Players {
		entry.After[i] = rerate(entry.Before, order, i, now)
		next.Ratings[who] = entry.After[i]
	}
	next.Receipts[id] = entry
	published, err := s.commit(next)
	if err != nil {
		if published {
			return entry, true, err
		}
		return receipt{}, false, err
	}
	return entry, true, nil
}
