package main

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

// Opt-in Mac capture. Each SDL client only sees the controls for its own
// hand. Sessions stay in the test proxy, never in client arguments or files.
func TestNativeEast(t *testing.T) {
	root := os.Getenv("SHARDS_EAST_CAPTURE")
	if root == "" {
		t.Skip("set SHARDS_EAST_CAPTURE to an empty output directory")
	}
	if !filepath.IsAbs(root) {
		t.Fatal("absolute capture directory required")
	}
	for _, mode := range []string{"ranked", "casual"} {
		t.Run(mode, func(t *testing.T) {
			ctx, cancel := context.WithTimeout(context.Background(), 4*time.Minute)
			a := testHouse(t, demoRules)
			l := newLeague(ctx, a, a.book, "")
			l.pick = func() byte { return 2 }
			router := tableRoutes(ctx, &floor{}, l)
			t.Cleanup(func() { cancel(); router.sockets.Wait(); l.wait() })
			done := make(chan error, 4)
			for i, name := range []string{"east", "south", "west", "north"} {
				_, auth := fixtureUser(t, a, name)
				listener := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
					if r.URL.Path == rankedPath {
						r.Header.Set("Authorization", "Bearer "+auth.Session)
					}
					router.ServeHTTP(w, r)
				}))
				t.Cleanup(listener.Close)
				dir := filepath.Join(root, mode, name)
				if err := os.MkdirAll(dir, 0700); err != nil {
					t.Fatal(err)
				}
				out, err := os.OpenFile(filepath.Join(dir, "play.log"), os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0600)
				if err != nil {
					t.Fatal(err)
				}
				args := []string{"--out", dir, "--silent", "--east", "--relay", "-ShardsLanguage", []string{"zh", "en"}[i%2]}
				if i < 2 {
					args = append(args, "--touch")
				}
				if mode == "ranked" {
					args = append(args, "--ranked")
				} else {
					args = append(args, "--second")
				}
				cmd := exec.CommandContext(ctx, "../build/macosx/Shards-test", args...)
				cmd.Env = append(os.Environ(), "SHARDS_ONLINE_URL="+strings.Replace(listener.URL, "http:", "ws:", 1)+playPath)
				cmd.Stdout, cmd.Stderr = out, out
				go func() {
					err := cmd.Run()
					out.Close()
					if err != nil {
						err = fmt.Errorf("%s: %w", name, err)
					}
					done <- err
				}()
			}
			for range seats {
				if err := <-done; err != nil {
					cancel()
					t.Error(err)
				}
			}
			if t.Failed() {
				return
			}
			key := 2
			if mode == "casual" {
				key = 3
			}
			var seated [seats]bool
			for _, name := range []string{"east", "south", "west", "north"} {
				p := filepath.Join(root, mode, name)
				log, err := os.ReadFile(filepath.Join(p, "play.log"))
				if err != nil {
					t.Fatal(err)
				}
				for i := range seats {
					if strings.Contains(string(log), fmt.Sprintf("Online table=%d bodies=0 role=%d\n", key, i+1)) {
						seated[i] = true
					}
				}
				for _, mark := range []string{"east-menu", "east-deal", "east-mid", "east-next", "east-result"} {
					if _, err := os.Stat(filepath.Join(p, mark+".ppm")); err != nil {
						t.Error(err)
					}
				}
			}
			if seated != [seats]bool{true, true, true, true} {
				t.Fatalf("court %d missing seats: %v", key, seated)
			}
			a.book.mu.Lock()
			defer a.book.mu.Unlock()
			if mode == "ranked" {
				if len(a.book.Receipts) != 1 || len(a.book.Ledger.Admissions) != 1 {
					t.Fatal("ranked receipt count")
				}
				for _, r := range a.book.Receipts {
					if r.Forfeits != 0 || r.Points == [seats]int32{} {
						t.Fatal("incomplete East game")
					}
					t.Log("East points", r.Points, "prizes", r.Awards)
				}
			} else if len(a.book.Receipts) != 0 || len(a.book.Ledger.Admissions) != 0 {
				t.Fatal("casual changed ranked progress")
			}
		})
	}
}
