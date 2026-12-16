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
	"net"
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
	// Both indices share the book lock and are rebuilt from the validated
	// snapshot at startup. Resuming a device never scans unrelated wallets.
	devices    map[[32]byte]string
	names      map[string]string
	deviceGate chan struct{}
	gate       chan struct{}
	mu         sync.Mutex
	sessions   map[[32]byte]session
	since      time.Time
	attempts   map[string]int
}

func newHouse(s *standings, p tokenRules) (*house, error) {
	if !p.valid() || s.Ledger == nil {
		return nil, errors.New("missing player store or invalid game token policy")
	}
	if err := s.cancel(0); err != nil {
		return nil, err
	}
	a := &house{book: s, rules: p, now: time.Now, gate: make(chan struct{}, 2), deviceGate: make(chan struct{}, 4),
		sessions: map[[32]byte]session{}, attempts: map[string]int{}, devices: map[[32]byte]string{}, names: map[string]string{}}
	for _, w := range s.Ledger.Players {
		a.index(wallet{}, w)
	}
	return a, nil
}
func (a *house) index(old, w wallet) {
	for _, g := range old.Devices {
		delete(a.devices, g.Digest)
	}
	for _, g := range w.Devices {
		a.devices[g.Digest] = w.ID
	}
	a.names[w.Name] = w.ID
}

// Only use the TCP peer. Untrusted forwarding headers must not reset limits.
// The reverse proxy can be a shared peer, so give it a separate, larger budget.
func (a *house) allowed(addr, name string) bool {
	host, _, err := net.SplitHostPort(addr)
	if err != nil {
		host = addr
	}
	peer := "peer:" + host
	a.mu.Lock()
	defer a.mu.Unlock()
	now := a.now()
	if now.Before(a.since) || now.Sub(a.since) >= time.Minute {
		a.since = now
		clear(a.attempts)
		a.prune(now)
	}
	if a.attempts[peer] >= 120 || a.attempts[name] >= 8 || len(a.attempts) >= 8192 {
		return false
	}
	a.attempts[name]++
	a.attempts[peer]++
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
	s := a.sessions[key]
	if !a.now().Before(s.expires) {
		return ""
	}
	return s.id
}

// Register a connection for immediate revocation on logout or recovery.
// Disconnecting a socket does not consume the login session.
func (a *house) bind(r *http.Request, id string, cancel context.CancelFunc) func() {
	key, _ := bearer(r)
	a.mu.Lock()
	defer a.mu.Unlock()
	s, ok := a.sessions[key]
	if !ok || s.id != id || !a.now().Before(s.expires) {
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
	if s.failed != nil {
		s.mu.Unlock()
		return reply, s.failed
	}
	w := s.Ledger.Players[a.names[v.Name]]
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
	if s.failed != nil {
		return reply, s.failed
	}
	current, exists := s.Ledger.Players[w.ID]
	previous := current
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
		if a.names[v.Name] != "" {
			return reply, errDenied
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
		a.index(previous, current)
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
	kind, _, _ := mime.ParseMediaType(r.Header.Get("Content-Type"))
	if kind != "application/json" || (op != "register" && op != "login" && op != "recover" && op != "logout") {
		w.WriteHeader(400)
		return
	}
	if op == "logout" || (op == "login" && len(r.Header.Values("Authorization")) != 0) {
		key, ok := bearer(r)
		if !ok {
			w.WriteHeader(401)
			return
		}
		d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 128))
		d.DisallowUnknownFields()
		var empty *struct{}
		if d.Decode(&empty) != nil || empty == nil || d.Decode(&empty) != io.EOF {
			w.WriteHeader(400)
			return
		}
		if !a.allowed(r.RemoteAddr, op+":"+string(key[:])) {
			w.WriteHeader(429)
			return
		}
		select {
		case a.deviceGate <- struct{}{}:
		default:
			w.WriteHeader(429)
			return
		}
		if op == "logout" {
			err := a.signOut(key)
			<-a.deviceGate
			switch {
			case errors.Is(err, errDenied):
				w.WriteHeader(401)
			case err != nil:
				w.WriteHeader(503)
			default:
				w.WriteHeader(http.StatusNoContent)
			}
			return
		}
		body, err := a.resumeDevice(key)
		<-a.deviceGate
		respondLogin(w, l, body, err)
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
	if !a.allowed(r.RemoteAddr, "user:"+input.Name) {
		w.WriteHeader(429)
		return
	}
	select {
	case a.gate <- struct{}{}:
	default:
		w.WriteHeader(429)
		return
	}
	body, err := a.authenticate(op, input, r.Header.Get("X-Shards-Remember") == "1")
	<-a.gate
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
