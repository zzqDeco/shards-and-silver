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
	Device   string      `json:"device,omitempty"`
	Recovery string      `json:"recovery,omitempty"`
}
type session struct {
	device  [32]byte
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
func (a *house) authenticate(action string, v loginRequest, remember bool) (loginResponse, error) {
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
	salt := w.Login.Salt
	if action != "login" {
		rand.Read(salt[:])
	}
	verified := derive(v.Password, salt)

	// Serialize issuance with recovery and sign-out, without holding the
	// standings lock during password derivation. Keep concurrent payouts.
	s.mu.Lock()
	defer s.mu.Unlock()
	current, exists := s.Ledger.Players[w.ID]
	switch action {
	case "login":
		if subtle.ConstantTimeCompare(verified.Hash[:], current.Login.Hash[:]) != 1 || !exists {
			return reply, errDenied
		}
	case "recover":
		code := sha256.Sum256([]byte(v.Recovery))
		if !exists || subtle.ConstantTimeCompare(code[:], current.Recovery[:]) != 1 {
			return reply, errDenied
		}
		current.Devices = nil
	case "register":
		for _, other := range s.Ledger.Players {
			if other.Name == v.Name {
				return reply, errDenied
			}
		}
		current.Name = v.Name
		current.ID = hex.EncodeToString(randomBytes(16))
	default:
		return reply, errDenied
	}
	if action != "login" {
		reply.Recovery = base64.RawURLEncoding.EncodeToString(randomBytes(24))
		current.Login = verified
		current.Recovery = sha256.Sum256([]byte(reply.Recovery))
	}
	var device, evicted [32]byte
	if remember {
		reply.Device = base64.RawURLEncoding.EncodeToString(randomBytes(32))
		device = sha256.Sum256([]byte(reply.Device))
		evicted = current.remember(device, a.now())
	}
	if action != "login" || remember {
		next := s.Ledger.clone()
		next.Players[current.ID] = current
		if action == "register" {
			next.post(current.ID, "welcome", 0, a.rules.Initial, a.now())
		}
		if err := s.commitLedger(next); err != nil {
			return loginResponse{}, err
		}
	}
	a.mu.Lock()
	defer a.mu.Unlock()
	if action == "recover" || evicted != [32]byte{} {
		a.endSessions(current.ID, evicted)
	}
	a.issue(&reply, current.ID, device)
	return reply, nil
}

func randomBytes(n int) []byte { b := make([]byte, n); rand.Read(b); return b }

func (a *house) account(w http.ResponseWriter, r *http.Request, l *league) {
	w.Header().Set("Cache-Control", "no-store")
	op := r.PathValue("action")
	if op == "logout" {
		if key, ok := bearer(r); ok {
			if err := a.signOut(key); err != nil {
				w.WriteHeader(503)
				return
			}
		}
		w.WriteHeader(http.StatusNoContent)
		return
	}
	// Reuse the existing HTTPS login route. A device grant is never a
	// WebSocket access token, and no token travels in the URL.
	if op == "login" && len(r.Header.Values("Authorization")) != 0 {
		key, ok := bearer(r)
		if !ok {
			w.WriteHeader(401)
			return
		}
		body, err := a.resumeDevice(key)
		respondLogin(w, l, body, err)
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
	body, err := a.authenticate(op, input, r.Header.Get("X-Shards-Remember") == "1")
	respondLogin(w, l, body, err)
}

func respondLogin(w http.ResponseWriter, l *league, body loginResponse, err error) {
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
