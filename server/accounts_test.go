package main

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"
	"time"
)

func testHouse(t *testing.T, p tokenRules) *house {
	t.Helper()
	dir := t.TempDir()
	if err := stateTask(dir, "init", ""); err != nil {
		t.Fatal(err)
	}
	return reopen(t, dir, p)
}

func reopen(t *testing.T, dir string, p tokenRules) *house {
	t.Helper()
	b, err := loadStandings(filepath.Join(dir, "standings.json"))
	if err != nil {
		t.Fatal(err)
	}
	a, err := newHouse(b, p)
	if err != nil {
		t.Fatal(err)
	}
	return a
}

func handler(a *house) http.Handler {
	return tableRoutes(context.Background(), &floor{}, newLeague(context.Background(), a, a.book, ""))
}

func accountRequest(t *testing.T, h http.Handler, action, token string, body any, status int) loginResponse {
	t.Helper()
	if token != "" && body == nil {
		body = struct{}{}
	}
	b, _ := json.Marshal(body)
	r := httptest.NewRequest("POST", accountPath+action, bytes.NewReader(b))
	r.Header.Set("Content-Type", "application/json")
	if token != "" {
		r.Header.Set("Authorization", "Bearer "+token)
	}
	w := httptest.NewRecorder()
	h.ServeHTTP(w, r)
	if w.Code != status || w.Header().Get("Cache-Control") != "no-store" {
		t.Fatalf("%s status %d, want %d", action, w.Code, status)
	}
	var res loginResponse
	if status == 200 && (json.Unmarshal(w.Body.Bytes(), &res) != nil || len(res.Session) != 43) {
		t.Fatal("invalid session response")
	}
	return res
}
func subject(a *house, session string) string {
	req := httptest.NewRequest("GET", playPath, nil)
	req.Header.Set("Authorization", "Bearer "+session)
	req.Header.Set("X-Player", "other")
	return a.identify(req)
}

func fixtureUser(t *testing.T, a *house, name string) (string, loginResponse) {
	t.Helper()
	res := accountRequest(t, handler(a), "register", "", loginRequest{Name: name, Password: "isolated test input " + name}, 200)
	id := subject(a, res.Session)
	if id == "" || id == name {
		t.Fatal("client-selected subject")
	}
	return id, res
}

func TestAccountRecovery(t *testing.T) {
	a := testHouse(t, demoRules)
	h := handler(a)
	id, res := fixtureUser(t, a, "Player")
	if len(res.Recovery) != 32 || a.book.Ledger.Players[id].Balance != demoRules.Initial {
		t.Fatal("registration incomplete")
	}
	v := loginRequest{Name: "player", Password: "isolated test input Player"}
	accountRequest(t, h, "register", "", v, 401)
	accountRequest(t, h, "login", "", loginRequest{Name: "player", Password: "different example value"}, 401)
	accountRequest(t, h, "login", "", map[string]string{"name": "player", "password": v.Password, "account": id}, 400)
	token := accountRequest(t, h, "login", "", v, 200).Session
	if subject(a, token) != id || subject(a, "invalid") != "" {
		t.Fatal("wrong login identity")
	}
	prev, _ := a.view(context.Background(), id, 0)
	if _, err := a.claim(context.Background(), id, 0, prev.period); err != nil {
		t.Fatal(err)
	}
	joined, cancel := context.WithCancel(context.Background())
	r := httptest.NewRequest("GET", playPath, nil)
	r.Header.Set("Authorization", "Bearer "+token)
	defer a.bind(r, id, cancel)()
	recover := loginRequest{Name: "player", Password: "different recovery value", Recovery: "unrelated"}
	accountRequest(t, h, "recover", "", recover, 401)
	recover.Recovery = res.Recovery
	current := accountRequest(t, h, "recover", "", recover, 200)
	select {
	case <-joined.Done():
	case <-time.After(time.Second):
		t.Fatal("previous socket not revoked")
	}
	if subject(a, current.Session) != id || subject(a, token) != "" || subject(a, res.Session) != "" || current.Recovery == recover.Recovery {
		t.Fatal("session or recovery rotation")
	}
	accountRequest(t, h, "recover", "", recover, 401)
	accountRequest(t, h, "login", "", v, 401)
	accountRequest(t, h, "login", "", v, 429)
	accountRequest(t, h, "logout", current.Session, nil, 204)
	if subject(a, current.Session) != "" {
		t.Fatal("logout failed")
	}
	restarted := reopen(t, filepath.Dir(a.book.path), demoRules)
	next := accountRequest(t, handler(restarted), "login", "", loginRequest{Name: "player", Password: recover.Password}, 200)
	view, _ := restarted.view(context.Background(), id, 0)
	if subject(restarted, next.Session) != id || view.balance != "40" || !view.claimed || view.offer == prev.offer {
		t.Fatal("identity or balance changed")
	}
	restarted.now = func() time.Time { return time.Now().Add(13 * time.Hour) }
	if subject(restarted, next.Session) != "" {
		t.Fatal("expired session")
	}
	b, err := os.ReadFile(a.book.path)
	if err != nil {
		t.Fatal(err)
	}
	for _, secret := range []string{v.Password, res.Session, res.Recovery, recover.Password, current.Recovery, next.Session} {
		if bytes.Contains(b, []byte(secret)) {
			t.Fatal("plaintext secret stored")
		}
	}
}

func TestInvalidBearerIsolatedFromPeerBudget(t *testing.T) {
	a := testHouse(t, demoRules)
	h := handler(a)
	user := loginRequest{Name: "realuser", Password: "isolated test input realuser"}
	dev := rememberUser(t, a, "register", user, 200)
	proxyAddr := "198.51.100.10:4000"
	post := func(action, token string, body any, want int) loginResponse {
		t.Helper()
		if token != "" && body == nil {
			body = struct{}{}
		}
		b, _ := json.Marshal(body)
		r := httptest.NewRequest("POST", accountPath+action, bytes.NewReader(b))
		r.RemoteAddr = proxyAddr
		r.Header.Set("Content-Type", "application/json")
		if token != "" {
			r.Header.Set("Authorization", "Bearer "+token)
		}
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		if w.Code != want {
			t.Fatalf("%s status %d, want %d", action, w.Code, want)
		}
		var res loginResponse
		if want == 200 {
			_ = json.Unmarshal(w.Body.Bytes(), &res)
		}
		return res
	}
	// Saturate the invalid-bearer budget with 120 bogus tokens through the shared proxy.
	for i := range 120 {
		bogus := base64.RawURLEncoding.EncodeToString([]byte(fmt.Sprintf("%032d", i)))
		op := "login"
		if i%2 == 1 {
			op = "logout"
		}
		post(op, bogus, nil, 401)
	}
	// 121st bogus bearer hits 429 on its own isolated budget.
	post("login", base64.RawURLEncoding.EncodeToString([]byte(fmt.Sprintf("%032d", 999))), nil, 429)
	// Legitimate password login, registration, device resume, and logout through the same proxy still succeed.
	pw := post("login", "", user, 200)
	post("register", "", loginRequest{Name: "otheruser", Password: "isolated test input otheruser"}, 200)
	post("login", dev.Device, nil, 200)
	post("logout", pw.Session, nil, 204)
}

func TestAttemptsMapEvictsWithoutGlobalLockout(t *testing.T) {
	a := testHouse(t, demoRules)
	// Put an actively abused account and peer in the map first.
	for range 8 {
		if !a.allowed("198.51.100.5:1000", "user:abused") {
			t.Fatal("abused setup failed")
		}
	}
	if a.allowed("198.51.100.5:1000", "user:abused") {
		t.Fatal("abused account not rate limited")
	}
	// Spray more than maxAttemptEntries distinct single-hit keys from distinct peers.
	for i := range maxAttemptEntries + 500 {
		ip := fmt.Sprintf("10.%d.%d.%d:1234", (i>>16)&255, (i>>8)&255, i&255)
		if !a.allowed(ip, fmt.Sprintf("user:spray-%d", i)) {
			t.Fatalf("global lockout at spray %d", i)
		}
	}
	if !a.allowed("203.0.113.9:4321", "user:legit") {
		t.Fatal("legitimate user locked out after spray")
	}
	if a.allowed("198.51.100.5:1000", "user:abused") {
		t.Fatal("high-count abused account lost its rate limit during eviction")
	}
	if len(a.attempts) > maxAttemptEntries+2 {
		t.Fatalf("attempts map grew unbounded: %d", len(a.attempts))
	}
}

func TestNonRememberedSessionCap(t *testing.T) {
	a := testHouse(t, demoRules)
	now := time.Now().Truncate(time.Second)
	a.now = func() time.Time { return now }
	user := loginRequest{Name: "capuser", Password: "isolated test input capuser"}
	first, err := a.authenticate("register", user, false)
	if err != nil {
		t.Fatal(err)
	}
	id := subject(a, first.Session)
	sessions := []string{first.Session}
	for range maxUnrememberedSessions {
		now = now.Add(time.Second)
		res, err := a.authenticate("login", user, false)
		if err != nil {
			t.Fatal(err)
		}
		sessions = append(sessions, res.Session)
	}
	if subject(a, sessions[0]) != "" {
		t.Fatal("earliest non-remembered session was not evicted at cap")
	}
	for i := 1; i < len(sessions); i++ {
		if subject(a, sessions[i]) != id {
			t.Fatalf("session %d unexpectedly evicted", i)
		}
	}
	if len(a.sessions) != maxUnrememberedSessions {
		t.Fatalf("got %d sessions, want %d", len(a.sessions), maxUnrememberedSessions)
	}
	// If the earliest remaining session is bound to a live WS, evict the earliest unbound one instead.
	boundCtx, cancel := context.WithCancel(context.Background())
	req := httptest.NewRequest("GET", rankedPath, nil)
	req.Header.Set("Authorization", "Bearer "+sessions[1])
	defer a.bind(req, id, cancel)()
	now = now.Add(time.Second)
	if _, err := a.authenticate("login", user, false); err != nil {
		t.Fatal(err)
	}
	if boundCtx.Err() != nil || subject(a, sessions[1]) != id || subject(a, sessions[2]) != "" {
		t.Fatal("session cap evicted a bound session instead of an unbound one")
	}
}
