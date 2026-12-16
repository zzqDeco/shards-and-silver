package main

import (
	"context"
	"crypto/sha256"
	"errors"
	"fmt"
	"maps"
	"slices"
	"strconv"
	"time"
)

// Integer game tokens. Policy changes apply only to new ledger entries.
type tokenRules struct{ Initial, Daily, Entry, ResetHour int64 }

var demoRules = tokenRules{Initial: 10, Daily: 30, Entry: 5, ResetHour: 4}

func (p tokenRules) valid() bool {
	return p.Initial >= 0 && p.Initial <= 1_000_000 && p.Daily > 0 && p.Daily <= 1_000_000 &&
		p.Entry > 0 && p.Entry <= 1_000_000 && p.ResetHour >= 0 && p.ResetHour < 24
}
func (p tokenRules) period(t time.Time) uint64 {
	return uint64((t.Unix() + (8-p.ResetHour)*3600) / 86400)
}

type wallet struct {
	ID, Name string
	Login    verifier
	Recovery [32]byte
	Balance  int64
	Claimed  uint64
	Devices  []deviceGrant `json:",omitempty"`
}
type posting struct {
	Account, Kind string
	Reference     uint64
	Change        int64
	Time          time.Time
}
type admission struct {
	Players [seats]string
	Offers  [seats]uint64
	Layout  byte
	Price   int64
	Status  string
}
type ledger struct {
	Players    map[string]wallet
	Admissions map[uint64]admission
	Journal    []posting
}

func newLedger() *ledger {
	return &ledger{Players: make(map[string]wallet), Admissions: make(map[uint64]admission)}
}
func (v *ledger) clone() *ledger {
	// Posted entries are immutable. Cap the shared prefix so the first
	// append allocates privately. Device-only updates never copy history.
	history := v.Journal[:len(v.Journal):len(v.Journal)]
	return &ledger{maps.Clone(v.Players), maps.Clone(v.Admissions), history}
}
func (v *ledger) post(id, kind string, ref uint64, change int64, now time.Time) {
	w := v.Players[id]
	w.Balance += change
	if kind == "daily" {
		w.Claimed = ref
	}
	v.Players[id] = w
	v.Journal = append(v.Journal, posting{id, kind, ref, change, now.UTC()})
}
func (v *ledger) refund(id uint64, now time.Time) {
	slot := v.Admissions[id]
	for _, who := range slot.Players {
		if who != "" {
			v.post(who, "refund", id, slot.Price, now)
		}
	}
	slot.Status = "refunded"
	v.Admissions[id] = slot
}

func (s *standings) commitLedger(v *ledger) error {
	next := s.season
	next.Ledger = v
	return s.commit(next)
}

// An incomplete game cannot survive a service restart. Amounts are read
// from the original admission, never from today's configuration.
func (s *standings) cancel(id uint64) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.Ledger == nil {
		return nil
	}
	var v *ledger
	for key, slot := range s.Ledger.Admissions {
		if slot.Status == "held" && (id == 0 || key == id) {
			if v == nil {
				v = s.Ledger.clone()
			}
			v.refund(key, time.Now())
		}
	}
	if v == nil {
		return nil
	}
	return s.commitLedger(v)
}

func (a *house) quote(w wallet, layout byte) uint64 {
	digest := sha256.Sum256([]byte(fmt.Sprintf("%s/%d/%d/%x", w.ID, layout, a.rules.Entry, w.Login.Salt)))
	return le.Uint64(digest[:]) | 1
}
func (a *house) profile(w wallet, layout byte, day uint64) profile {
	return profile{
		period: day, offer: a.quote(w, layout),
		claimed: w.Claimed >= day, eligible: w.Balance >= a.rules.Entry,
		balance: strconv.FormatInt(w.Balance, 10),
		gift:    strconv.FormatInt(a.rules.Daily, 10), fee: strconv.FormatInt(a.rules.Entry, 10),
	}
}
func (a *house) view(_ context.Context, id string, layout byte) (profile, error) {
	s := a.book
	s.mu.Lock()
	defer s.mu.Unlock()
	w, ok := s.Ledger.Players[id]
	if !ok || s.failed != nil {
		return profile{}, errUnavailable
	}
	return a.profile(w, layout, a.rules.period(a.now())), nil
}
func (a *house) claim(_ context.Context, id string, layout byte, day uint64) (profile, error) {
	s := a.book
	s.mu.Lock()
	defer s.mu.Unlock()
	now := a.now()
	w, ok := s.Ledger.Players[id]
	if !ok || s.failed != nil || day != a.rules.period(now) || w.Claimed > day {
		return profile{}, errUnavailable
	}
	if w.Claimed != day {
		next := s.Ledger.clone()
		next.post(id, "daily", day, a.rules.Daily, now)
		if err := s.commitLedger(next); err != nil {
			return profile{}, err
		}
	}
	return a.profile(s.Ledger.Players[id], layout, day), nil
}

var errUnavailable = errors.New("account service unavailable")
var errAdmission = errors.New("ranked entry unavailable")

func (a *house) authorize(ctx context.Context, id uint64, layout byte, ids [seats]string, offers [seats]uint64) error {
	s := a.book
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.failed != nil || ctx.Err() != nil {
		return errUnavailable
	}
	if slot, ok := s.Ledger.Admissions[id]; ok {
		if slot.Layout == layout && slot.Players == ids && slot.Offers == offers && slot.Status != "refunded" {
			return nil
		}
		return errAdmission
	}
	if id == 0 || id <= s.LegacyThrough || id != s.Next || layout > 1 {
		return errAdmission
	}
	for i, who := range ids {
		w, ok := s.Ledger.Players[who]
		if !ok || who == "" || slices.Contains(ids[:i], who) || a.quote(w, layout) != offers[i] || w.Balance < a.rules.Entry {
			return errAdmission
		}
	}
	next := s.Ledger.clone()
	now := a.now()
	for _, who := range ids {
		next.post(who, "hold", id, -a.rules.Entry, now)
	}
	next.Admissions[id] = admission{ids, offers, layout, a.rules.Entry, "held"}
	return s.commitLedger(next)
}
