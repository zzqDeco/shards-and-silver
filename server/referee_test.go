package main

import (
	"bytes"
	"context"
	"io"
	"os"
	"os/exec"
	"testing"
	"time"
)

func TestRefereeRejectsBadFrames(t *testing.T) {
	sink, err := os.OpenFile(os.DevNull, os.O_WRONLY, 0)
	if err != nil {
		t.Fatal(err)
	}
	defer sink.Close()
	h := refereeHeader('F', snapshotBytes)
	valid := append(h[:], make([]byte, snapshotBytes)...)
	valid[8], valid[8+28] = seats, 4
	for _, tc := range []struct {
		name string
		pos  int
		v    byte
	}{
		{"valid", -1, 0}, {"version", 2, 0}, {"type", 3, 'M'},
		{"size", 5, 0}, {"seats", 8, 1}, {"index", 8 + 12, seats},
		{"layout", 8 + 24, 1}, {"phase", 8 + 28, 8}, {"round", 8 + 36, 3},
	} {
		t.Run(tc.name, func(t *testing.T) {
			msg := bytes.Clone(valid)
			if tc.pos >= 0 {
				msg[tc.pos] = tc.v
			}
			r := &referee{input: sink, output: io.NopCloser(bytes.NewReader(msg)), stop: func() {}}
			if _, err := r.tick([moveBytes]byte{}, false); (err == nil) != (tc.pos == -1) {
				t.Fatal("incorrect frame validation", err)
			}
		})
	}
}

func TestNativeRefereePipeErrors(t *testing.T) {
	path := os.Getenv("SHARDS_REFEREE")
	if path == "" {
		t.Skip("set SHARDS_REFEREE to a locally built worker")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	start := refereeHeader('S', 1)
	hello := append(start[:], 1)
	move := refereeHeader('M', moveBytes)
	incomplete := append(hello, move[:]...)
	badVersion := bytes.Clone(hello)
	badVersion[2]++
	for _, input := range [][]byte{{0}, badVersion, incomplete, append(incomplete, 0)} {
		cmd := exec.CommandContext(ctx, path)
		cmd.Stdin = bytes.NewReader(input)
		var diag bytes.Buffer
		cmd.Stderr = &diag
		if err := cmd.Run(); err == nil || cmd.ProcessState.ExitCode() != 2 || diag.Len() == 0 {
			t.Fatal("malformed input did not produce a diagnostic failure", err)
		}
	}
	reader, writer, err := os.Pipe()
	if err != nil {
		t.Fatal(err)
	}
	reader.Close()
	defer writer.Close()
	cmd := exec.CommandContext(ctx, path)
	cmd.Stdin = bytes.NewReader(hello)
	cmd.Stdout = writer
	if err := cmd.Run(); err == nil || cmd.ProcessState.ExitCode() != 4 {
		t.Fatal("broken output pipe did not report a write failure", err)
	}
}
