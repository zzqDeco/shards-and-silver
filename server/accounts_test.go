package main

import (
	"bytes"
	"context"
	"encoding/json"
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
