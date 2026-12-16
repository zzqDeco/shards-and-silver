package main

import (
	"context"
	"crypto/sha256"
	"encoding/base64"
	"slices"
	"time"
)

const (
	maxDevices = 8
	deviceLife = 90 * 24 * time.Hour
)

// Only this verifier goes into snapshots. Device lists are immutable in
// committed wallets, since ledger.clone copies wallet values by value.
type deviceGrant struct {
	Digest [32]byte
	Until  int64
}

func (w *wallet) remember(key [32]byte, now time.Time) (evicted [32]byte) {
	devices := make([]deviceGrant, 0, maxDevices)
	for _, g := range w.Devices {
		if g.Until > now.Unix() && g.Digest != key {
			devices = append(devices, g)
		}
	}
	if len(devices) == maxDevices {
		evicted = devices[0].Digest
		devices = devices[1:]
	}
	w.Devices = append(devices, deviceGrant{key, now.Add(deviceLife).Unix()})
	return evicted
}

// Call with book.mu before house.mu whenever both locks are needed.
func (a *house) issue(reply *loginResponse, id string, device [32]byte) {
	a.prune(a.now())
	reply.player = id
	reply.Session = base64.RawURLEncoding.EncodeToString(randomBytes(32))
	life, cancel := context.WithTimeout(context.Background(), 12*time.Hour)
	a.sessions[sha256.Sum256([]byte(reply.Session))] = session{
		id: id, device: device, expires: a.now().Add(12 * time.Hour), ctx: life, close: cancel,
	}
}

// A zero device means account recovery. It also closes older, session-only builds.
func (a *house) endSessions(id string, device [32]byte) {
	for key, s := range a.sessions {
		if s.id == id && (device == [32]byte{} || device == s.device) {
			delete(a.sessions, key)
			s.close()
		}
	}
}

func (a *house) findDevice(key [32]byte) (wallet, int) {
	for _, w := range a.book.Ledger.Players {
		for i, g := range w.Devices {
			if g.Digest == key {
				return w, i
			}
		}
	}
	return wallet{}, -1
}

func (a *house) resumeDevice(key [32]byte) (loginResponse, error) {
	s := a.book
	s.mu.Lock()
	defer s.mu.Unlock()
	var reply loginResponse
	if s.failed != nil {
		return reply, s.failed
	}
	w, i := a.findDevice(key)
	now := a.now()
	if i < 0 || w.Devices[i].Until <= now.Unix() {
		return reply, errDenied
	}
	// Do not rewrite the season on every foreground or repeated launch.
	if w.Devices[i].Until <= now.Add(deviceLife-24*time.Hour).Unix() {
		w.remember(key, now)
		next := s.Ledger.clone()
		next.Players[w.ID] = w
		if err := s.commitLedger(next); err != nil {
			return reply, err
		}
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	a.endSessions(w.ID, key)
	a.issue(&reply, w.ID, key)
	return reply, nil
}

func (a *house) signOut(key [32]byte) error {
	s := a.book
	s.mu.Lock()
	defer s.mu.Unlock()
	a.mu.Lock()
	defer a.mu.Unlock()
	if current, ok := a.sessions[key]; ok {
		delete(a.sessions, key)
		current.close()
		if current.device == [32]byte{} {
			return nil
		}
		key = current.device
	}
	w, i := a.findDevice(key)
	if i < 0 {
		return nil
	}
	a.endSessions(w.ID, key)
	w.Devices = slices.Delete(slices.Clone(w.Devices), i, i+1)
	next := s.Ledger.clone()
	next.Players[w.ID] = w
	return s.commitLedger(next)
}
