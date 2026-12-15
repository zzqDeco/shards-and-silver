package main

import (
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"sync"
	"time"
)

// Ratings are standings only. They cannot be spent or converted into tokens.
type result struct {
	Players [3]string
	Scores  [3]uint32
}
type receipt struct {
	Result        result
	Before, After [3]rating
}
type season struct {
	Next     uint64
	Ratings  map[string]rating
	Receipts map[uint64]receipt
}
type standings struct {
	mu   sync.Mutex
	path string
	season
}

func loadStandings(path string) (*standings, error) {
	s := &standings{path: path}
	b, err := os.ReadFile(path)
	if errors.Is(err, os.ErrNotExist) {
		s.Ratings = make(map[string]rating)
		s.Receipts = make(map[uint64]receipt)
		return s, nil
	}
	if err != nil {
		return nil, err
	}
	if err = json.Unmarshal(b, &s.season); err != nil {
		return nil, err
	}
	if s.Ratings == nil || s.Receipts == nil {
		return nil, errors.New("incomplete standings")
	}
	for id, entry := range s.Receipts {
		if id == 0 || id > s.Next {
			return nil, errors.New("invalid match sequence")
		}
		for _, account := range entry.Result.Players {
			if _, ok := s.Ratings[account]; !ok {
				return nil, errors.New("missing account standings")
			}
		}
	}
	return s, nil
}

// One service process owns this private file. Publish all three standings
// and the idempotency receipt together, before showing the result.
func (s *standings) save() error {
	b, err := json.Marshal(s.season)
	if err != nil {
		return err
	}
	f, err := os.CreateTemp(filepath.Dir(s.path), ".standings-*")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	if _, err = f.Write(b); err == nil {
		err = f.Sync()
	}
	closed := f.Close()
	if err != nil {
		return err
	}
	if closed != nil {
		return closed
	}
	return os.Rename(f.Name(), s.path)
}
func (s *standings) allocate() (uint64, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.Next++
	if err := s.save(); err != nil {
		s.Next--
		return 0, err
	}
	return s.Next, nil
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
	if id == 0 || id != s.Next || uint64(r.Scores[0])+uint64(r.Scores[1])+uint64(r.Scores[2]) > 18 {
		return receipt{}, errors.New("invalid finish")
	}
	entry := receipt{Result: r}
	var existed [3]bool
	for i, who := range r.Players {
		if who == "" || who == r.Players[(i+1)%3] {
			return receipt{}, errors.New("invalid roster")
		}
		_, existed[i] = s.Ratings[who]
		entry.Before[i] = s.current(who)
	}
	now := time.Now().UTC()
	for i, who := range r.Players {
		entry.After[i] = rerate(entry.Before, r.Scores, i, now)
		s.Ratings[who] = entry.After[i]
	}
	s.Receipts[id] = entry
	if err := s.save(); err != nil {
		for i, who := range r.Players {
			if existed[i] {
				s.Ratings[who] = entry.Before[i]
			} else {
				delete(s.Ratings, who)
			}
		}
		delete(s.Receipts, id)
		return receipt{}, err
	}
	return entry, nil
}
