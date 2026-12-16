package main

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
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
		c := s.open(i, op, 0, order)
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
		m[0], m[8] = byte(i+1), 4
		s.send(c[i], m)
	}
	s.until(c[0], seats)
	c[1].CloseNow()
	s.until(c[0], 'P')
	if probe(2, 'U', id)[0] != 'X' {
		t.Fatal("impersonation")
	}
	c[1] = s.open(1, 'U', 0, id)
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
		crash()
	}
}
