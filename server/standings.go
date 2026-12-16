package main

import (
	"errors"
	"maps"
	"slices"
	"sync"
	"time"
)

// Ratings are standings only. They cannot be spent or converted into tokens.
type result struct {
	Players [seats]string
	Scores  [seats]uint32
}
type receipt struct {
	Result        result
	Before, After [seats]rating
}
type season struct {
	Ledger        *ledger `json:",omitempty"`
	Next          uint64
	LegacyThrough uint64 // last allocated ID before four-seat play
	Ratings       map[string]rating
	Receipts      map[uint64]receipt
}
type standings struct {
	mu     sync.Mutex
	path   string
	failed error
	season
}

func (s *standings) allocate() (uint64, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	next := s.season
	next.Next++
	if err := s.commit(next); err != nil {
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
	s.mu.Lock()
	defer s.mu.Unlock()
	if v, exists := s.Receipts[id]; exists {
		if v.Result != r {
			return receipt{}, errors.New("conflicting finish")
		}
		return v, nil
	}
	var total uint64
	for _, score := range r.Scores {
		total += uint64(score)
	}
	if id == 0 || id <= s.LegacyThrough || id != s.Next || total > 18 {
		return receipt{}, errors.New("invalid finish")
	}
	entry := receipt{Result: r}

	for i, who := range r.Players {
		if who == "" || slices.Contains(r.Players[:i], who) {
			return receipt{}, errors.New("invalid roster")
		}

		entry.Before[i] = s.current(who)
	}
	now := time.Now().UTC()
	next := s.season
	if s.Ledger != nil {
		slot := s.Ledger.Admissions[id]
		if slot.Status != "held" || slot.Players != r.Players {
			return receipt{}, errAdmission
		}
		next.Ledger = s.Ledger.clone()
		draw := allTied(r.Scores)
		next.Ledger.close(id, draw, now)
	}
	next.Ratings = maps.Clone(s.Ratings)
	next.Receipts = maps.Clone(s.Receipts)
	for i, who := range r.Players {
		entry.After[i] = rerate(entry.Before, r.Scores, i, now)
		next.Ratings[who] = entry.After[i]
	}
	next.Receipts[id] = entry
	if err := s.commit(next); err != nil {
		return receipt{}, err
	}
	return entry, nil
}
