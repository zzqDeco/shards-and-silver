package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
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
	id := subject(b, fresh.Session)
	accountRequest(t, handler(b), "logout", fresh.Device, nil, 503)
	if id == "" || subject(b, fresh.Session) != "" {
		t.Fatal("latched storage failure still accepted sessions")
	}
	bindCtx, bindCancel := context.WithCancel(context.Background())
	req := httptest.NewRequest("GET", rankedPath, nil)
	req.Header.Set("Authorization", "Bearer "+fresh.Session)
	b.bind(req, id, bindCancel)()
	if bindCtx.Err() == nil {
		t.Fatal("latched storage failure still bound sockets")
	}
	accountRequest(t, handler(b), "login", "", user, 503)
	accountRequest(t, handler(b), "login", fresh.Device, nil, 503)
	// Because the failed revocation never published, reopening the intact dir still works.
	reopened := reopen(t, dir, demoRules)
	accountRequest(t, handler(reopened), "login", fresh.Device, nil, 200)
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

func TestDeviceExpiryOrder(t *testing.T) {
	now := time.Now()
	w := wallet{}
	for i := byte(1); i <= maxDevices; i++ {
		w.remember([32]byte{i}, now.Add(time.Duration(i)*time.Hour))
	}
	w.Devices[0], w.Devices[3] = w.Devices[3], w.Devices[0]
	if got := w.remember([32]byte{9}, now); got != [32]byte{1} {
		t.Fatal("wrong device evicted after clock change")
	}
	w.Devices[3].Until = now.Unix()
	if got := w.remember([32]byte{10}, now); got != [32]byte{} || len(w.Devices) != maxDevices {
		t.Fatal("expired entry did not free capacity")
	}
}

func TestDeviceSnapshotChecks(t *testing.T) {
	a := testHouse(t, demoRules)
	u := rememberUser(t, a, "register", loginRequest{Name: "validation", Password: "isolated password fixture"}, 200)
	id := subject(a, u.Session)
	state := a.book.season
	v := state.Ledger.clone()
	w := v.Players[id]
	d := w.Devices[0]
	if !v.consistent(state) {
		t.Fatal("valid grant rejected")
	}
	many := make([]deviceGrant, maxDevices+1)
	for i := range many {
		many[i] = deviceGrant{[32]byte{byte(i + 1)}, d.Until}
	}
	for _, devices := range [][]deviceGrant{many, {d, d}, {{Digest: d.Digest}}, {{Until: d.Until}}} {
		w.Devices = devices
		v.Players[id] = w
		if v.consistent(state) {
			t.Fatal("invalid grant accepted")
		}
	}
}

func TestDeviceRenewWindow(t *testing.T) {
	a := testHouse(t, demoRules)
	now := time.Now().Truncate(time.Second)
	a.now = func() time.Time { return now }
	u := rememberUser(t, a, "register", loginRequest{Name: "window", Password: "isolated temporal test"}, 200)
	id := subject(a, u.Session)
	before := a.book.Ledger
	now = now.Add(24*time.Hour - time.Second)
	accountRequest(t, handler(a), "login", u.Device, nil, 200)
	if a.book.Ledger != before {
		t.Fatal("early renewal wrote snapshot")
	}
	now = now.Add(time.Second)
	accountRequest(t, handler(a), "login", u.Device, nil, 200)
	if a.book.Ledger.Players[id].Devices[0].Until != now.Add(deviceLife).Unix() {
		t.Fatal("missing renewal")
	}
}

func TestDeviceRequestLimits(t *testing.T) {
	a := testHouse(t, demoRules)
	h := handler(a)
	u := rememberUser(t, a, "register", loginRequest{Name: "limits", Password: "isolated request check"}, 200)
	accountRequest(t, h, "login", u.Device, map[string]string{"name": "extraneous"}, 400)
	accountRequest(t, h, "logout", u.Device, make([]byte, 4096), 400)
	b := reopen(t, filepath.Dir(a.book.path), demoRules)
	accountRequest(t, handler(b), "logout", u.Session, nil, 401)
	accountRequest(t, handler(b), "login", u.Device, nil, 200)
	for range 8 {
		accountRequest(t, h, "login", u.Device, nil, 200)
	}
	accountRequest(t, h, "login", u.Device, nil, 429)
	accountRequest(t, h, "logout", u.Device, nil, 204)
}

func TestIndependentResumeReplies(t *testing.T) {
	a := testHouse(t, demoRules)
	u := rememberUser(t, a, "register", loginRequest{Name: "overlap", Password: "isolated temporal test"}, 200)
	id := subject(a, u.Session)
	h := handler(a)
	r := accountRequest(t, h, "login", u.Device, nil, 200)
	other := accountRequest(t, h, "login", u.Device, nil, 200)
	if subject(a, r.Session) != id || subject(a, other.Session) != id {
		t.Fatal("overlapping renewal invalidated the first response")
	}
	accountRequest(t, h, "logout", u.Device, nil, 204)
	if subject(a, r.Session) != "" || subject(a, other.Session) != "" {
		t.Fatal("revocation missed a concurrent renewal")
	}
}

func TestIndependentPeerLimits(t *testing.T) {
	a := testHouse(t, demoRules)
	for i := range 120 {
		if !a.allowed("192.0.2.1:8000", string(rune(i))) {
			t.Fatal("unexpected contention between accounts")
		}
	}
	if a.allowed("192.0.2.1:8001", "another") || !a.allowed("192.0.2.2:8000", "another") {
		t.Fatal("incorrect peer grouping")
	}
}

func TestPostRenameSyncFailureKeepsHouseInSync(t *testing.T) {
	syncErr := errors.New("simulated directory sync failure")

	t.Run("signOut", func(t *testing.T) {
		a := testHouse(t, demoRules)
		dev := rememberUser(t, a, "register", loginRequest{Name: "syncout", Password: "isolated test user input"}, 200)
		id := subject(a, dev.Session)
		ctx, cancel := context.WithCancel(context.Background())
		req := httptest.NewRequest("GET", rankedPath, nil)
		req.Header.Set("Authorization", "Bearer "+dev.Session)
		defer a.bind(req, id, cancel)()
		a.book.syncDir = func(*os.File) error { return syncErr }
		accountRequest(t, handler(a), "logout", dev.Device, nil, 503)
		if !a.book.failedAtomic.Load() || len(a.devices) != 0 || len(a.sessions) != 0 {
			t.Fatal("in-memory house diverged after published signOut sync error")
		}
		select {
		case <-ctx.Done():
		case <-time.After(time.Second):
			t.Fatal("bound socket not revoked after published signOut")
		}
		reloaded := reopen(t, filepath.Dir(a.book.path), demoRules)
		accountRequest(t, handler(reloaded), "login", dev.Device, nil, 401)
	})

	t.Run("recover", func(t *testing.T) {
		a := testHouse(t, demoRules)
		user := loginRequest{Name: "syncrec", Password: "isolated test user input"}
		dev := rememberUser(t, a, "register", user, 200)
		id := subject(a, dev.Session)
		ctx, cancel := context.WithCancel(context.Background())
		req := httptest.NewRequest("GET", rankedPath, nil)
		req.Header.Set("Authorization", "Bearer "+dev.Session)
		defer a.bind(req, id, cancel)()
		a.book.syncDir = func(*os.File) error { return syncErr }
		accountRequest(t, handler(a), "recover", "", loginRequest{Name: user.Name, Password: "different recovery value", Recovery: dev.Recovery}, 503)
		if !a.book.failedAtomic.Load() || len(a.devices) != 0 || len(a.sessions) != 0 {
			t.Fatal("in-memory house diverged after published recover sync error")
		}
		select {
		case <-ctx.Done():
		case <-time.After(time.Second):
			t.Fatal("bound socket not revoked after published recover")
		}
	})

	t.Run("resumeDevice", func(t *testing.T) {
		a := testHouse(t, demoRules)
		now := time.Now().Truncate(time.Second)
		a.now = func() time.Time { return now }
		user := loginRequest{Name: "syncres", Password: "isolated test user input"}
		oldDev := rememberUser(t, a, "register", user, 200)
		now = now.Add(48 * time.Hour)
		keepDev := rememberUser(t, a, "login", user, 200)
		// Advance past oldDev's 90-day expiry while keepDev is past its 24h renew window.
		now = now.Add(deviceLife - 24*time.Hour)
		a.book.syncDir = func(*os.File) error { return syncErr }
		accountRequest(t, handler(a), "login", keepDev.Device, nil, 503)
		if !a.book.failedAtomic.Load() || len(a.devices) != 1 {
			t.Fatalf("device index not updated after published renewal sync error (devices=%d)", len(a.devices))
		}
		req := httptest.NewRequest("GET", "/", nil)
		req.Header.Set("Authorization", "Bearer "+oldDev.Device)
		oldKey, _ := bearer(req)
		if _, exists := a.devices[oldKey]; exists {
			t.Fatal("expired device remained in house index after published renewal")
		}
	})
}

func TestResumeDevicePreservesBoundSession(t *testing.T) {
	a := testHouse(t, demoRules)
	now := time.Now().Truncate(time.Second)
	a.now = func() time.Time { return now }
	u := rememberUser(t, a, "register", loginRequest{Name: "boundws", Password: "isolated test user input"}, 200)
	id := subject(a, u.Session)
	matchCtx, cancelMatch := context.WithCancel(context.Background())
	req := httptest.NewRequest("GET", rankedPath, nil)
	req.Header.Set("Authorization", "Bearer "+u.Session)
	unbind := a.bind(req, id, cancelMatch)

	// Advance past the 1-minute overlap window so an unbound session would be closed.
	now = now.Add(2 * time.Minute)
	renewed := accountRequest(t, handler(a), "login", u.Device, nil, 200)
	if matchCtx.Err() != nil || subject(a, u.Session) != id || subject(a, renewed.Session) != id {
		t.Fatal("background device renewal killed a session bound to a live match socket")
	}
	// Once unbound, a subsequent renewal cleans up the old session.
	unbind()
	now = now.Add(2 * time.Minute)
	accountRequest(t, handler(a), "login", u.Device, nil, 200)
	if subject(a, u.Session) != "" {
		t.Fatal("unbound old session was not cleaned up on renewal")
	}
}
