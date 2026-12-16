package main

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http/httptest"
	"os"
	"path/filepath"
	"sync"
	"testing"
	"time"
)

func rememberUser(t *testing.T, a *house, op string, body loginRequest, want int) loginResponse {
	t.Helper()
	data, _ := json.Marshal(body)
	r := httptest.NewRequest("POST", accountPath+op, bytes.NewReader(data))
	r.Header.Set("Content-Type", "application/json")
	r.Header.Set("X-Shards-Remember", "1")
	out := httptest.NewRecorder()
	handler(a).ServeHTTP(out, r)
	if out.Code != want || out.Header().Get("Cache-Control") != "no-store" {
		t.Fatalf("%s status %d, want %d", op, out.Code, want)
	}
	var result loginResponse
	if want == 200 {
		if json.Unmarshal(out.Body.Bytes(), &result) != nil || len(result.Device) != 43 || len(result.Session) != 43 || result.Device == result.Session {
			t.Fatal("invalid device grant")
		}
	} else if out.Body.Len() != 0 {
		t.Fatal("credential returned after failure")
	}
	return result
}

func TestRememberedDevices(t *testing.T) {
	a := testHouse(t, demoRules)
	dir := filepath.Dir(a.book.path)
	user := loginRequest{Name: "same", Password: "isolated test user input"}
	mac := rememberUser(t, a, "register", user, 200)
	id := subject(a, mac.Session)
	phone := rememberUser(t, a, "login", user, 200)
	if id == "" || subject(a, phone.Session) != id || subject(a, mac.Device) != "" || mac.Device == phone.Device {
		t.Fatal("device and play credentials not isolated")
	}
	accountRequest(t, handler(a), "login", mac.Session, nil, 401)
	accountRequest(t, handler(a), "login", mac.Device[:42], nil, 401)
	stored, err := os.ReadFile(a.book.path)
	if err != nil {
		t.Fatal(err)
	}
	for _, s := range []string{mac.Device, mac.Session, phone.Device, mac.Recovery, user.Password} {
		if bytes.Contains(stored, []byte(s)) {
			t.Fatal("secret in snapshot")
		}
	}
	b := reopen(t, dir, demoRules)
	if subject(b, mac.Session) != "" {
		t.Fatal("play session persisted")
	}
	restore := func(a *house, grant string) loginResponse {
		t.Helper()
		r := accountRequest(t, handler(a), "login", grant, nil, 200)
		if r.Device != "" || r.Recovery != "" || subject(a, r.Session) != id {
			t.Fatal("unexpected identity or credential")
		}
		return r
	}
	login := restore(b, mac.Device)
	other := restore(b, phone.Device)
	if subject(b, login.Session) != id {
		t.Fatal("one device displaced the other")
	}
	accountRequest(t, handler(b), "logout", mac.Device, nil, 204)
	if subject(b, login.Session) != "" || subject(b, other.Session) != id {
		t.Fatal("device logout crossed devices")
	}
	b = reopen(t, dir, demoRules)
	accountRequest(t, handler(b), "login", mac.Device, nil, 401)
	restore(b, phone.Device)
	newMac := rememberUser(t, b, "login", user, 200)
	newer := rememberUser(t, b, "recover", loginRequest{Name: user.Name, Password: "different temporary value", Recovery: mac.Recovery}, 200)
	if subject(b, newMac.Session) != "" || subject(b, newer.Session) != id {
		t.Fatal("recovery did not rotate sessions")
	}
	c := reopen(t, dir, demoRules)
	for _, v := range []string{newMac.Device, phone.Device} {
		accountRequest(t, handler(c), "login", v, nil, 401)
	}
	restore(c, newer.Device)
	if len(c.book.Ledger.Journal) != 1 || c.book.Ledger.Players[id].Balance != demoRules.Initial {
		t.Fatal("login changed balance")
	}
}
func TestGrantExpiryAndFailure(t *testing.T) {
	a := testHouse(t, demoRules)
	start := time.Now()
	now := start
	a.now = func() time.Time { return now }
	user := loginRequest{Name: "expiry", Password: "isolated test user input"}
	u := rememberUser(t, a, "register", user, 200)
	v := rememberUser(t, a, "login", user, 200)
	now = start.Add(deviceLife - time.Hour)
	accountRequest(t, handler(a), "login", u.Device, nil, 200)
	now = start.Add(deviceLife)
	accountRequest(t, handler(a), "login", v.Device, nil, 401)
	accountRequest(t, handler(a), "login", u.Device, nil, 200)
	now = now.Add(deviceLife)
	accountRequest(t, handler(a), "login", u.Device, nil, 401)
	dir := filepath.Dir(a.book.path)
	a.book.path = filepath.Join(dir, "missing", "standings.json")
	rememberUser(t, a, "login", user, 503)
	b := reopen(t, dir, demoRules)
	if len(b.book.Ledger.Players) != 1 || len(b.book.Ledger.Journal) != 1 {
		t.Fatal("failed grant changed durable identity")
	}
	fresh := rememberUser(t, b, "login", user, 200)
	b.book.path = filepath.Join(dir, "missing", "standings.json")
	accountRequest(t, handler(b), "logout", fresh.Device, nil, 503)
	accountRequest(t, handler(b), "login", fresh.Device, nil, 503)
}
func TestConcurrentResumeLogout(t *testing.T) {
	a := testHouse(t, demoRules)
	dev := rememberUser(t, a, "register", loginRequest{Name: "race", Password: "temporary test input"}, 200)
	r := httptest.NewRequest("GET", "/", nil)
	r.Header.Set("Authorization", "Bearer "+dev.Device)
	key, _ := bearer(r)
	ctx, stop := context.WithCancel(context.Background())
	defer stop()
	r.Header.Set("Authorization", "Bearer "+dev.Session)
	defer a.bind(r, subject(a, dev.Session), stop)()
	var wg sync.WaitGroup
	for range 8 {
		wg.Add(1)
		go func() {
			defer wg.Done()
			_, err := a.resumeDevice(key)
			if err != nil && err != errDenied {
				t.Error("refresh failure")
			}
		}()
	}
	if err := a.signOut(key); err != nil {
		t.Fatal(err)
	}
	wg.Wait()
	select {
	case <-ctx.Done():
	case <-time.After(time.Second):
		t.Fatal("socket remained connected")
	}
	if len(a.sessions) != 0 {
		t.Fatal("logout raced a new session")
	}
	fresh := reopen(t, filepath.Dir(a.book.path), demoRules)
	accountRequest(t, handler(fresh), "login", dev.Device, nil, 401)
}

func TestDeviceLimitAndBackup(t *testing.T) {
	a := testHouse(t, demoRules)
	password := loginRequest{Name: "backup", Password: "unique isolated test input"}
	issued := rememberUser(t, a, "register", password, 200)
	id := subject(a, issued.Session)
	first := issued
	now := time.Now()
	a.now = func() time.Time { return now }
	for range maxDevices {
		now = now.Add(2 * time.Minute)
		issued = rememberUser(t, a, "login", password, 200)
	}
	if len(a.book.Ledger.Players[id].Devices) != maxDevices {
		t.Fatal("wrong device bound")
	}
	accountRequest(t, handler(a), "login", first.Device, nil, 401)
	if subject(a, first.Session) != "" {
		t.Fatal("evicted device still signed in")
	}
	snap := filepath.Join(t.TempDir(), "before-update")
	if err := stateTask(filepath.Dir(a.book.path), "backup", snap); err != nil {
		t.Fatal(err)
	}
	dir := t.TempDir()
	if err := stateTask(dir, "restore", snap); err != nil {
		t.Fatal(err)
	}
	b := reopen(t, dir, demoRules)
	restored := accountRequest(t, handler(b), "login", issued.Device, nil, 200)
	if subject(b, restored.Session) != id {
		t.Fatal("wrong account restored")
	}
	accountRequest(t, handler(b), "logout", restored.Session, nil, 204)
	accountRequest(t, handler(reopen(t, dir, demoRules)), "login", issued.Device, nil, 401)
}
