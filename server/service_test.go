package main

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptrace"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
	"testing"
	"time"
)

// Exercise the compiled server on loopback. Account data exists only in
// t.TempDir. Killing this child simulates power loss between hold and score.
func TestProcessLedger(t *testing.T) {
	binary, worker := os.Getenv("SHARDS_SERVICE"), os.Getenv("SHARDS_REFEREE")
	if binary == "" || worker == "" {
		t.Skip("requires locally compiled relay and referee")
	}
	dir := t.TempDir()
	ctx, cancel := context.WithTimeout(context.Background(), 40*time.Second)
	defer cancel()
	admin := func(op, file string) {
		cmd := exec.CommandContext(ctx, binary, "-season-dir", dir, "-state", op, "-snapshot", file)
		if err := cmd.Run(); err != nil {
			t.Fatal(op, err)
		}
	}
	admin("init", "")
	url := "127.0.0.1:0"
	var child *exec.Cmd
	start := func() {
		child = exec.CommandContext(ctx, binary, "-listen", url, "-season-dir", dir, "-players", "-referee", worker)
		pipe, err := child.StdoutPipe()
		if err != nil {
			t.Fatal(err)
		}
		if err = child.Start(); err != nil {
			t.Fatal(err)
		}
		line, err := bufio.NewReader(pipe).ReadString('\n')
		if err != nil || !strings.HasPrefix(line, "Listening on 127.0.0.1:") {
			t.Fatal("server startup", err)
		}
		url = strings.TrimSpace(strings.TrimPrefix(line, "Listening on "))
	}
	crash := func() {
		if child != nil {
			child.Process.Kill()
			child.Wait()
			child = nil
		}
	}
	defer crash()
	start()
	if probe := os.Getenv("SHARDS_PLAYER_PROBE"); probe != "" {
		fileDir := filepath.Join(t.TempDir(), "login")
		run := func(args ...string) {
			t.Helper()
			cmd := exec.CommandContext(ctx, probe, args...)
			cmd.Env = append(os.Environ(), "SHARDS_ONLINE_URL=ws://"+url+playPath, "SHARDS_TEST_LOGIN_PATH="+fileDir)
			if out, err := cmd.CombinedOutput(); err != nil {
				t.Fatalf("native transport %v: %s %v", args, out, err)
			}
		}
		run()
		run("restore")
		crash()
		run("offline")
		start()
		run("logout")
		run("signed-out")
		t.Log("native device login survived app restart, offline launch and service restart, then signed out")
	}
	login := func(name, op string) string {
		payload, _ := json.Marshal(loginRequest{Name: name, Password: "local-only trial for " + name})
		resp, err := http.Post("http://"+url+accountPath+op, "application/json", bytes.NewReader(payload))
		if err != nil {
			t.Fatal(err)
		}
		defer resp.Body.Close()
		var reply loginResponse
		if resp.StatusCode != 200 || json.NewDecoder(resp.Body).Decode(&reply) != nil || reply.Session == "" {
			t.Fatal("login refused", resp.StatusCode)
		}
		return reply.Session
	}
	s := &arena{T: t, ctx: ctx}
	probe := func(i int, op byte, order uint64) []byte {
		s.urls[i] = "ws://" + url + playPath
		c := s.open(i, op, s.dealt, order)
		defer c.CloseNow()
		return s.read(c)
	}
	amount := func(v []byte) string {
		if len(v) != 98 || v[0] != 'A' {
			t.Fatal("expected authenticated view")
		}
		return string(bytes.TrimRight(v[26:50], "\x00"))
	}
	names := []string{"merlin", "fen", "cove", "rose"}
	for i, name := range names {
		s.sessions[i] = login(name, "register")
		v := probe(i, 'P', 0)
		if amount(v) != "10" {
			t.Fatal("initial grant")
		}
		s.offers[i] = le.Uint64(v[10:])
		if amount(probe(i, 'G', le.Uint64(v[2:]))) != "40" {
			t.Fatal("missing gift")
		}
	}
	c, id := s.seat(0)
	for i := range c {
		if amount(probe(i, 'P', 0)) != "35" {
			t.Fatal("hold missing")
		}
		m := make([]byte, moveBytes)
		if !isRiichi(s.dealt) {
			m[0], m[4], m[8] = byte(i+1), s.dealt, 4
			s.send(c[i], m)
		}
	}
	if isRiichi(s.dealt) {
		s.until(c[0], 'M')
	} else {
		s.until(c[0], seats)
	}
	c[1].CloseNow()
	frame := s.read(c[0])
	if isRiichi(s.dealt) {
		if len(frame) != 512 || frame[8] != 'd' {
			t.Fatal("East did not continue")
		}
	} else if len(frame) != snapshotBytes || frame[28] != 4 {
		t.Fatal("disconnect paused the active seat")
	}
	if probe(2, 'U', id)[0] != 'U' {
		t.Fatal("occupied seat was not retryable")
	}
	c[1] = s.open(1, 'U', s.dealt, id)
	if s.until(c[1], 'S')[1] != 2 || amount(probe(1, 'P', 0)) != "35" {
		t.Fatal("resume charged twice")
	}
	file := filepath.Join(t.TempDir(), "running.snapshot")
	admin("backup", file)
	crash()
	for _, conn := range c {
		conn.CloseNow()
	}
	for i := range 2 {
		if i == 1 {
			dir = t.TempDir()
			admin("restore", file)
		}
		start()
		for seat, name := range names {
			if probe(seat, 'P', 0)[0] != 'I' {
				t.Fatal("old session survived")
			}
			s.sessions[seat] = login(name, "login")
			v := probe(seat, 'P', 0)
			if amount(v) != "40" || v[1]&1 == 0 || amount(probe(seat, 'G', le.Uint64(v[2:]))) != "40" || le.Uint32(v[22:]) != 0 {
				t.Fatal("refund or claim replay")
			}
		}
		if i == 0 {
			crash()
		}
	}

	// SIGTERM while the server is reading an account request must still
	// deliver the one-time registration code and refund the held entry.
	c, id = s.seat(0)
	payload, _ := json.Marshal(loginRequest{Name: "lastplayer", Password: "isolated registration test"})
	req, err := http.NewRequestWithContext(ctx, "POST", "http://"+url+accountPath+"register", bytes.NewReader(payload))
	if err != nil {
		t.Fatal(err)
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Expect", "100-continue")
	signalled := make(chan error, 1)
	trace := &httptrace.ClientTrace{Got100Continue: func() {
		signalled <- child.Process.Signal(syscall.SIGTERM)
	}}
	resp, err := http.DefaultClient.Do(req.WithContext(httptrace.WithClientTrace(ctx, trace)))
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	var reply loginResponse
	if resp.StatusCode != 200 || json.NewDecoder(resp.Body).Decode(&reply) != nil || reply.Recovery == "" {
		t.Fatal("registration interrupted during shutdown")
	}
	select {
	case err := <-signalled:
		if err != nil {
			t.Fatal(err)
		}
	default:
		t.Fatal("server did not acknowledge the pending request")
	}
	if err := child.Wait(); err != nil {
		t.Fatal(err)
	}
	child = nil
	for _, conn := range c {
		conn.CloseNow()
	}
	saved, err := loadStandings(filepath.Join(dir, "standings.json"))
	if err != nil || saved.Ledger == nil || saved.Ledger.Admissions[id].Status != "refunded" {
		t.Fatal("shutdown did not persist the refund", err)
	}
	for _, who := range saved.Ledger.Admissions[id].Players {
		if saved.Ledger.Players[who].Balance != 40 {
			t.Fatal("incorrect refund on shutdown")
		}
	}
}
