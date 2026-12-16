package main

import (
	"context"
	"crypto/pbkdf2"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"mime"
	"net/http"
	"strings"
	"sync"
	"time"
	"unicode/utf8"
)

const accountPath = "/shards/v1/account/"
const iterations = 600000

type verifier struct {
	Salt [16]byte
	Hash [32]byte
}

func derive(secret string, salt [16]byte) verifier {
	hash, err := pbkdf2.Key(sha256.New, secret, salt[:], iterations, 32)
	if err != nil {
		panic(err)
	} // fixed, valid PBKDF2 parameters
	return verifier{salt, [32]byte(hash)}
}

type loginRequest struct {
	Name     string `json:"name"`
	Password string `json:"password"`
	Recovery string `json:"recovery,omitempty"`
}
type activeSeat struct {
	Match  uint64 `json:"match"`
	Layout byte   `json:"layout"`
	Role   int    `json:"role"`
}
type loginResponse struct {
	player   string
	Active   *activeSeat `json:"active,omitempty"`
	Session  string      `json:"session"`
	Recovery string      `json:"recovery,omitempty"`
}
type session struct {
	id      string
	expires time.Time
	ctx     context.Context
	close   context.CancelFunc
}
type house struct {
	book  *standings
	rules tokenRules
	now   func() time.Time
	// One expensive verification at a time, independent of physics and scores.
	gate     chan struct{}
	mu       sync.Mutex
	sessions map[[32]byte]session
	since    time.Time
	attempts map[string]int
	total    int
}

func newHouse(s *standings, p tokenRules) (*house, error) {
	if !p.valid() || s.Ledger == nil {
		return nil, errors.New("missing player store or invalid game token policy")
	}
	if err := s.cancel(0); err != nil {
		return nil, err
	}
	return &house{book: s, rules: p, now: time.Now, gate: make(chan struct{}, 1), sessions: map[[32]byte]session{}, attempts: map[string]int{}}, nil
}
func (a *house) allowed(name string) bool {
	a.mu.Lock()
	defer a.mu.Unlock()
	now := a.now()
	if now.Sub(a.since) >= time.Minute {
		a.since = now
		clear(a.attempts)
		a.total = 0
		a.prune(now)
	}
	if a.total >= 40 || a.attempts[name] >= 8 {
		return false
	}
	a.attempts[name]++
	a.total++
	return true
}
func (a *house) prune(now time.Time) {
	for k, s := range a.sessions {
		if !now.Before(s.expires) {
			delete(a.sessions, k)
			s.close()
		}
	}
}
func bearer(r *http.Request) ([32]byte, bool) {
	h := r.Header.Values("Authorization")
	if len(h) != 1 || !strings.HasPrefix(h[0], "Bearer ") || len(h[0]) != 7+43 {
		return [32]byte{}, false
	}
	return sha256.Sum256([]byte(h[0][7:])), true
}
func (a *house) identify(r *http.Request) string {
	key, ok := bearer(r)
	if !ok {
		return ""
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	a.prune(a.now())
	return a.sessions[key].id
}

// Register a connection for immediate revocation on logout or recovery.
// Disconnecting a socket does not consume the login session.
func (a *house) bind(r *http.Request, id string, cancel context.CancelFunc) func() {
	key, _ := bearer(r)
	a.mu.Lock()
	defer a.mu.Unlock()
	s, ok := a.sessions[key]
	if !ok || s.id != id {
		cancel()
		return func() {}
	}
	unbind := context.AfterFunc(s.ctx, cancel)
	return func() { unbind() }
}

func validLogin(v loginRequest) bool {
	n := utf8.RuneCountInString(v.Password)
	return len(v.Name) >= 3 && len(v.Name) <= 32 && strings.Trim(v.Name, "abcdefghijklmnopqrstuvwxyz0123456789_-") == "" &&
		n >= 15 && n <= 128 && strings.TrimSpace(v.Password) != "" && len(v.Recovery) <= 64
}

var errDenied = errors.New("account request rejected")

// Registration, recovery-code rotation and the initial credit each share
// one durable transaction. The secret material itself is never logged.
func (a *house) authenticate(action string, v loginRequest) (loginResponse, error) {
	var reply loginResponse
	s := a.book
	s.mu.Lock()
	var w wallet
	for _, candidate := range s.Ledger.Players {
		if candidate.Name == v.Name {
			w = candidate
			break
		}
	}
	s.mu.Unlock()
	existing := w.ID != ""
	salt := w.Login.Salt
	if action != "login" {
		rand.Read(salt[:])
	}
	verifier := derive(v.Password, salt)
	switch action {
	case "login":
		if subtle.ConstantTimeCompare(verifier.Hash[:], w.Login.Hash[:]) != 1 || !existing {
			return reply, errDenied
		}
	case "register", "recover":
		if action == "register" {
			if existing {
				return reply, errDenied
			}
			w.Name = v.Name
			w.ID = hex.EncodeToString(randomBytes(16))
		} else {
			code := sha256.Sum256([]byte(v.Recovery))
			if !existing || subtle.ConstantTimeCompare(code[:], w.Recovery[:]) != 1 {
				return reply, errDenied
			}
		}
		reply.Recovery = base64.RawURLEncoding.EncodeToString(randomBytes(24))
		if err := a.writeIdentity(action, w, verifier, sha256.Sum256([]byte(reply.Recovery))); err != nil {
			return loginResponse{}, err
		}
	default:
		return reply, errDenied
	}
	reply.player = w.ID
	reply.Session = base64.RawURLEncoding.EncodeToString(randomBytes(32))
	a.mu.Lock()
	defer a.mu.Unlock()
	if action == "recover" {
		for key, other := range a.sessions {
			if other.id == w.ID {
				delete(a.sessions, key)
				other.close()
			}
		}
	}
	life, closeSession := context.WithTimeout(context.Background(), 12*time.Hour)
	a.sessions[sha256.Sum256([]byte(reply.Session))] = session{w.ID, a.now().Add(12 * time.Hour), life, closeSession}
	return reply, nil
}

func randomBytes(n int) []byte { b := make([]byte, n); rand.Read(b); return b }

func (a *house) writeIdentity(action string, w wallet, v verifier, recovery [32]byte) error {
	s := a.book
	s.mu.Lock()
	defer s.mu.Unlock()
	next := s.Ledger.clone()
	if action == "recover" {
		// Keep any awards, claims and entry holds accrued during derivation.
		current := next.Players[w.ID]
		if current.Recovery != w.Recovery {
			return errDenied
		}
		w = current
	} else {
		for _, other := range next.Players {
			if other.Name == w.Name {
				return errDenied
			}
		}
	}
	w.Login = v
	w.Recovery = recovery
	next.Players[w.ID] = w
	if action == "register" {
		next.post(w.ID, "welcome", 0, a.rules.Initial, a.now())
	}
	return s.commitLedger(next)
}

func (a *house) account(w http.ResponseWriter, r *http.Request, l *league) {
	w.Header().Set("Cache-Control", "no-store")
	op := r.PathValue("action")
	if op == "logout" {
		if key, ok := bearer(r); ok {
			a.mu.Lock()
			if s, ok := a.sessions[key]; ok {
				delete(a.sessions, key)
				s.close()
			}
			a.mu.Unlock()
		}
		w.WriteHeader(http.StatusNoContent)
		return
	}
	kind, _, _ := mime.ParseMediaType(r.Header.Get("Content-Type"))
	if kind != "application/json" || (op != "register" && op != "login" && op != "recover") {
		w.WriteHeader(400)
		return
	}
	var input loginRequest
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 2048))
	d.DisallowUnknownFields()
	if d.Decode(&input) != nil || d.Decode(&struct{}{}) != io.EOF {
		w.WriteHeader(400)
		return
	}
	input.Name = strings.ToLower(input.Name)
	if !validLogin(input) {
		w.WriteHeader(400)
		return
	}
	select {
	case a.gate <- struct{}{}:
		defer func() { <-a.gate }()
	default:
		w.WriteHeader(429)
		return
	}
	if !a.allowed(input.Name) {
		w.WriteHeader(429)
		return
	}
	body, err := a.authenticate(op, input)
	if err != nil {
		if errors.Is(err, errDenied) {
			w.WriteHeader(401)
		} else {
			w.WriteHeader(503)
		}
		return
	}
	w.Header().Set("Content-Type", "application/json")
	body.Active = l.seatFor(body.player)
	json.NewEncoder(w).Encode(body)
}
