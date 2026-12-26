package main

import (
	"context"
	"crypto/sha256"
	"encoding/base64"
	"slices"
	"time"
)

const (
	maxDevices              = 8
	maxUnrememberedSessions = 8
	deviceLife              = 90 * 24 * time.Hour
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
		oldest := 0
		for i, g := range devices {
			if g.Until < devices[oldest].Until {
				oldest = i
			}
		}
		evicted = devices[oldest].Digest
		devices = slices.Delete(devices, oldest, oldest+1)
	}
	w.Devices = append(devices, deviceGrant{key, now.Add(deviceLife).Unix()})
	return evicted
}

// Call with book.mu before house.mu whenever both locks are needed.
func (a *house) issue(reply *loginResponse, id string, device [32]byte) {
	now := a.now()
	a.prune(now)
	if device == [32]byte{} {
		a.trimUnremembered(id, maxUnrememberedSessions-1)
	}
	reply.player = id
	reply.Session = base64.RawURLEncoding.EncodeToString(randomBytes(32))
	life, cancel := context.WithTimeout(context.Background(), 12*time.Hour)
	a.sessions[sha256.Sum256([]byte(reply.Session))] = session{
		id: id, device: device, expires: now.Add(12 * time.Hour), ctx: life, close: cancel,
	}
}

func (a *house) trimUnremembered(id string, keep int) {
	for {
		count := 0
		var victim [32]byte
		var victimSess session
		haveVictim := false
		for k, s := range a.sessions {
			if s.id != id || s.device != [32]byte{} {
				continue
			}
			count++
			if !haveVictim ||
				(victimSess.bound > 0 && s.bound == 0) ||
				((victimSess.bound > 0) == (s.bound > 0) && s.expires.Before(victimSess.expires)) {
				victim, victimSess, haveVictim = k, s, true
			}
		}
		if count <= keep || !haveVictim {
			return
		}
		delete(a.sessions, victim)
		victimSess.close()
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
	if w, ok := a.book.Ledger.Players[a.devices[key]]; ok {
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
		old := w
		w.remember(key, now)
		next := s.Ledger.clone()
		next.Players[w.ID] = w
		published, err := s.commitLedger(next)
		if published {
			a.index(old, w)
		}
		if err != nil {
			return reply, err
		}
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	// Keep recent replies usable if foreground and reconnect overlap,
	// and never close a session bound to an active match WebSocket.
	for k, session := range a.sessions {
		if session.device == key && session.bound == 0 && !session.expires.After(now.Add(12*time.Hour-time.Minute)) {
			delete(a.sessions, k)
			session.close()
		}
	}
	a.issue(&reply, w.ID, key)
	return reply, nil
}

func (a *house) signOut(key [32]byte) error {
	s := a.book
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.failed != nil {
		return s.failed
	}
	a.mu.Lock()
	if current, ok := a.sessions[key]; ok && a.now().Before(current.expires) {
		if current.device == [32]byte{} {
			delete(a.sessions, key)
			current.close()
			a.mu.Unlock()
			return nil
		}
		key = current.device
	}
	a.mu.Unlock()
	w, i := a.findDevice(key)
	if i < 0 {
		return errDenied
	}
	w.Devices = slices.Delete(slices.Clone(w.Devices), i, i+1)
	next := s.Ledger.clone()
	next.Players[w.ID] = w
	published, err := s.commitLedger(next)
	if published {
		delete(a.devices, key)
		a.mu.Lock()
		a.endSessions(w.ID, key)
		a.mu.Unlock()
	}
	return err
}
