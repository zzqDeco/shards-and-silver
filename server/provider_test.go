package main

import (
	"context"
	"encoding/json"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"
)

// The test authority recognizes a fixed marker with no value outside this
// in-process fixture. Never read an account from a client-supplied label.
func TestPrivateAuthority(t *testing.T) {
	dir, err := os.MkdirTemp("", "ss-")
	if err != nil {
		t.Fatal(err)
	}
	defer os.RemoveAll(dir)
	path := filepath.Join(dir, "auth.sock")
	ln, err := net.Listen("unix", path)
	if err != nil {
		t.Fatal(err)
	}
	pending := make(chan struct{}, 4)
	release := make(chan struct{})
	var viewMu sync.Mutex
	var viewBarrier chan struct{}
	var viewGate chan struct{}
	var expectViewLayout byte = randomTable
	s := &http.Server{Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var q request
		if json.NewDecoder(r.Body).Decode(&q) != nil || r.Header.Get("X-Player") != "" {
			w.WriteHeader(400)
			return
		}
		var v response
		switch r.URL.Path {
		case "/identify":
			if q.Account != "" {
				w.WriteHeader(400)
				return
			}
			switch r.Header.Get("Authorization") {
			case "Bearer fixture":
				v.Account = "registered"
			case "Bearer visitor":
				v.Account = "outside"
			case "Bearer pending":
				pending <- struct{}{}
				<-release
				v.Account = "registered"
			case "Bearer offline":
				w.WriteHeader(503)
				return
			default:
				w.WriteHeader(401)
				return
			}
		case "/view", "/claim":
			if r.Header.Get("Authorization") != "" {
				w.WriteHeader(400)
				return
			}
			viewMu.Lock()
			wantLayout, barrier, gate := expectViewLayout, viewBarrier, viewGate
			viewMu.Unlock()
			if r.URL.Path == "/view" && wantLayout != randomTable && q.Layout != wantLayout {
				t.Errorf("/view layout = %d, want concrete %d", q.Layout, wantLayout)
			}
			if r.URL.Path == "/view" && barrier != nil {
				barrier <- struct{}{}
				<-gate
			}
			v.Account = "registered"
			v.Balance = "4.25"
			v.Period = 7
			v.Claimed = r.URL.Path == "/claim" && q.Period == v.Period
			if offer := map[string]uint64{"a": 23, "b": 43, "c": 159, "d": 173, "paid": 173}[q.Account]; offer != 0 {
				v.Account, v.Offer, v.Eligible, v.Fee = q.Account, offer, true, "0.00"
				if q.Account == "paid" {
					v.Fee = "0.01"
				}
			}
		case "/authorize":
			if len(q.Players) == seats && q.Players[3] == "paid" {
				t.Error("attempted paid entry without a refund or award contract")
			}
			v.Authorized = q.Match == 11 && q.Layout == 1 && len(q.Players) == seats && len(q.Offers) == seats
		default:
			w.WriteHeader(404)
			return
		}
		json.NewEncoder(w).Encode(v)
	})}
	go s.Serve(ln)
	defer s.Close()
	a := localProvider(path)
	defer a.client.CloseIdleConnections()
	req := httptest.NewRequest(http.MethodGet, playPath+"?account=not-me", nil)
	req.Header.Set("X-Player", "not-me")
	req.Header.Set("X-Forwarded-User", "not-me")
	if a.identify(req) != "" {
		t.Fatal("identity from client fields")
	}
	req.Header.Set("Authorization", "Bearer not-me")
	if a.identify(req) != "" {
		t.Fatal("unverified identity")
	}
	req.Header.Set("Authorization", "Bearer fixture")
	who := a.identify(req)
	if who != "registered" {
		t.Fatal("trusted subject not used")
	}
	req.Header.Add("Authorization", "Bearer fixture")
	if a.identify(req) != "" {
		t.Fatal("ambiguous identity")
	}
	ctx := context.Background()
	t.Run("active seat", func(t *testing.T) {
		l := newLeague(ctx, a, &standings{}, "")
		l.active = &contest{id: 53, layout: 1, ids: [seats]string{"a", "registered", "c", "d"}}
		h := tableRoutes(ctx, &floor{}, l)
		for _, tc := range []struct {
			name, auth, body string
			status           int
			want             string
		}{
			{"owner", "Bearer fixture", "{}", 200, `{"active":{"match":53,"layout":1,"role":2}}`},
			{"other user", "Bearer visitor", "{}", 200, "{}"},
			{"missing", "", "{}", 401, ""},
			{"invalid", "Bearer unknown", "{}", 401, ""},
			{"unavailable", "Bearer offline", "{}", 503, ""},
			{"forged subject", "Bearer visitor", `{"account":"registered"}`, 400, ""},
			{"trailing data", "Bearer fixture", "{}{}", 400, ""},
			{"null", "Bearer fixture", "null", 400, ""},
			{"large body", "Bearer fixture", "{}" + strings.Repeat(" ", 128), 400, ""},
			{"large header", "Bearer " + strings.Repeat("x", 4096), "{}", 431, ""},
		} {
			t.Run(tc.name, func(t *testing.T) {
				req := httptest.NewRequest("POST", accountPath+"active?account=registered", strings.NewReader(tc.body))
				req.Header.Set("Content-Type", "application/json")
				req.Header.Set("X-Player", "registered")
				if tc.auth != "" {
					req.Header.Set("Authorization", tc.auth)
				}
				w := httptest.NewRecorder()
				h.ServeHTTP(w, req)
				if w.Code != tc.status || w.Header().Get("Cache-Control") != "no-store" || strings.TrimSpace(w.Body.String()) != tc.want {
					t.Fatalf("unexpected seat response, status %d", w.Code)
				}
			})
		}
		for _, path := range []string{"login", "register", "recover", "logout"} {
			w := httptest.NewRecorder()
			h.ServeHTTP(w, httptest.NewRequest("POST", accountPath+path, nil))
			if w.Code != http.StatusNotFound {
				t.Fatal("exposed local account route", path)
			}
		}
	})
	t.Run("bounded lookups", func(t *testing.T) {
		h := tableRoutes(ctx, &floor{}, newLeague(ctx, a, &standings{}, ""))
		lookup := func(token string) int {
			req := httptest.NewRequest("POST", accountPath+"active", strings.NewReader("{}"))
			req.Header.Set("Authorization", "Bearer "+token)
			req.Header.Set("Content-Type", "application/json")
			w := httptest.NewRecorder()
			h.ServeHTTP(w, req)
			return w.Code
		}
		done := make(chan int, 4)
		for range 4 {
			go func() { done <- lookup("pending") }()
		}
		timeout := time.After(2 * time.Second)
		for range 4 {
			select {
			case <-pending:
			case <-timeout:
				close(release)
				t.Fatal("authority did not receive four lookups")
			}
		}
		// Malformed or unauthenticated requests must fail before consuming lookup slots.
		badAuthReq := httptest.NewRequest("POST", accountPath+"active", strings.NewReader("{}"))
		badAuthReq.Header.Set("Content-Type", "application/json")
		badAuthW := httptest.NewRecorder()
		h.ServeHTTP(badAuthW, badAuthReq)
		if badAuthW.Code != http.StatusUnauthorized {
			t.Fatalf("missing auth while slots busy = %d, want 401", badAuthW.Code)
		}
		badBodyReq := httptest.NewRequest("POST", accountPath+"active", strings.NewReader(`{"extra":1}`))
		badBodyReq.Header.Set("Authorization", "Bearer fixture")
		badBodyReq.Header.Set("Content-Type", "application/json")
		badBodyW := httptest.NewRecorder()
		h.ServeHTTP(badBodyW, badBodyReq)
		if badBodyW.Code != http.StatusBadRequest {
			t.Fatalf("bad body while slots busy = %d, want 400", badBodyW.Code)
		}
		status := lookup("fixture")
		close(release)
		for range 4 {
			if <-done != 200 {
				t.Error("interrupted an in-flight lookup")
			}
		}
		if status != 429 || lookup("fixture") != 200 {
			t.Fatal("lookup limit or release failed")
		}
	})
	if _, err := a.view(ctx, "another", 0); err == nil {
		t.Fatal("unrelated profile")
	}
	if v, err := a.view(ctx, who, 0); err != nil || v.balance != "4.25" || v.claimed {
		t.Fatal("bad profile")
	}
	if v, err := a.claim(ctx, who, 0, 7); err != nil || !v.claimed {
		t.Fatal("claim not confirmed")
	}
	ids := [seats]string{"a", "b", "c", "d"}
	offers := [seats]uint64{23, 43, 159, 173}
	barrier := make(chan struct{}, seats)
	gate := make(chan struct{})
	viewMu.Lock()
	expectViewLayout, viewBarrier, viewGate = 1, barrier, gate
	viewMu.Unlock()
	authErr := make(chan error, 1)
	go func() { authErr <- a.authorize(ctx, 11, 1, ids, offers) }()
	for range seats {
		select {
		case <-barrier:
		case <-time.After(2 * time.Second):
			close(gate)
			t.Fatal("authorize did not run all four view prechecks concurrently")
		}
	}
	close(gate)
	viewMu.Lock()
	viewBarrier, viewGate = nil, nil
	viewMu.Unlock()
	if err := <-authErr; err != nil {
		t.Fatal("concurrent authorize failed:", err)
	}
	if a.authorize(ctx, 10, 1, ids, offers) == nil {
		t.Fatal("invalid admission decision")
	}
	ids[3] = "paid"
	if v, err := a.view(ctx, ids[3], 1); err != nil || v.eligible || a.authorize(ctx, 11, 1, ids, offers) == nil {
		t.Fatal("unsafe paid admission with the ratings-only provider")
	}
	viewMu.Lock()
	expectViewLayout = randomTable
	viewMu.Unlock()
	s.Close()
	if a.identify(httptest.NewRequest("GET", playPath, nil)) != "" {
		t.Fatal("no identity authority")
	}
}

// Run two independent service processes against the same private season.
// The parent retains no in-memory ratings between starts.
func TestSeasonRestart(t *testing.T) {
	if phase := os.Getenv("SHARDS_SEASON_PHASE"); phase != "" {
		path := os.Getenv("SHARDS_SEASON_TEST_FILE")
		book, err := loadStandings(path)
		if err != nil {
			t.Fatal(err)
		}
		match := result{[seats]string{"a", "b", "c", "d"}, [seats]uint32{9, 6, 3}}
		if phase == "write" {
			for range 6 {
				id, err := book.allocate()
				if err != nil {
					t.Fatal(err)
				}
				if _, err = book.record(id, match); err != nil {
					t.Fatal(err)
				}
			}
			id, err := book.allocate()
			if err != nil {
				t.Fatal(err)
			}
			match.Players = [seats]string{"e", "f", "g", "h"}
			if _, err = book.record(id, match); err != nil {
				t.Fatal(err)
			}
			return
		}
		r := book.lookup("a")
		if r.Played != 6 || r.LP == 0 || r.MMR <= 1500 || r.RD >= 200 || r != book.Receipts[6].After[0] || book.Next != 7 {
			t.Fatal("rank not restored", r)
		}
		provisional := book.lookup("e")
		if provisional.Played != 1 || provisional.LP != 0 || provisional.MMR <= 1500 || provisional != book.Receipts[7].After[0] {
			t.Fatal("placement not restored")
		}
		if _, err := book.record(6, match); err != nil || r != book.lookup("a") {
			t.Fatal("duplicate after restart")
		}
		if id, err := book.allocate(); err != nil || id != 8 {
			t.Fatal("match ID reused")
		}
		return
	}
	path := filepath.Join(t.TempDir(), "season.json")
	for _, phase := range []string{"write", "read"} {
		proc := exec.Command(os.Args[0], "-test.run=^TestSeasonRestart$")
		proc.Env = append(os.Environ(), "SHARDS_SEASON_PHASE="+phase, "SHARDS_SEASON_TEST_FILE="+path)
		if out, err := proc.CombinedOutput(); err != nil {
			t.Fatalf("%s: %s %v", phase, out, err)
		}
	}
}

func TestStorageFailure(t *testing.T) {
	dir := t.TempDir()
	p := filepath.Join(dir, "season.json")
	if err := os.WriteFile(p, []byte("{}"), 0600); err != nil {
		t.Fatal(err)
	}
	if _, err := loadStandings(p); err == nil {
		t.Fatal("invalid data silently reset")
	}
	book, err := loadStandings(filepath.Join(dir, "valid.json"))
	if err != nil {
		t.Fatal(err)
	}
	id, err := book.allocate()
	if err != nil {
		t.Fatal(err)
	}
	book.path = filepath.Join(dir, "missing", "season.json")
	_, err = book.record(id, result{[seats]string{"a", "b", "c", "d"}, [seats]uint32{8, 6, 4}})
	if err == nil || book.lookup("a").Played != 0 || len(book.Receipts) != 0 || len(book.Ratings) != 0 {
		t.Fatal("uncommitted result visible")
	}
}
