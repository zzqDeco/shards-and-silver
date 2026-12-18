package main

import (
	"context"
	"errors"
	"io"
	"os"
	"os/exec"
	"time"
)

type referee struct {
	cmd    *exec.Cmd
	stop   context.CancelFunc
	input  io.WriteCloser
	output io.ReadCloser
	layout byte
}

func startReferee(parent context.Context, path string, layout byte) (*referee, error) {
	ctx, stop := context.WithCancel(parent)
	cmd := exec.CommandContext(ctx, path)
	cmd.Stderr = os.Stderr
	input, err := cmd.StdinPipe()
	if err != nil {
		stop()
		return nil, err
	}
	output, err := cmd.StdoutPipe()
	if err != nil {
		input.Close()
		stop()
		return nil, err
	}
	if err = cmd.Start(); err != nil {
		input.Close()
		output.Close()
		stop()
		return nil, err
	}
	r := &referee{cmd, stop, input, output, layout}
	var ready [1]byte
	err = r.exchange('S', []byte{layout}, 'R', ready[:])
	if err != nil || ready[0] != layout {
		r.close()
		return nil, errors.New("referee failed to start")
	}
	return r, nil
}

func (r *referee) close() {
	r.input.Close()
	r.stop()
	r.cmd.Wait()
}

// Private pipe header shared with native/referee.cpp. Include both the framing
// version and game protocol so an incompatible worker fails before admission.
func refereeHeader(kind byte, size int) [8]byte {
	return [8]byte{'S', 'R', 2, kind, byte(size), byte(size >> 8), protocolVersion, 0}
}

func (r *referee) exchange(request byte, payload []byte, response byte, dest []byte) error {
	// A stalled worker must not hold the sole table until the match deadline.
	timeout := time.AfterFunc(5*time.Second, r.stop)
	defer timeout.Stop()
	h := refereeHeader(request, len(payload))
	if _, err := r.input.Write(h[:]); err != nil {
		return err
	}
	if _, err := r.input.Write(payload); err != nil {
		return err
	}
	if _, err := io.ReadFull(r.output, h[:]); err != nil {
		return err
	}
	if h != refereeHeader(response, len(dest)) {
		return errors.New("invalid referee header")
	}
	_, err := io.ReadFull(r.output, dest)
	return err
}

func (r *referee) tick(move [moveBytes]byte, skip bool) ([]byte, error) {
	kind, payload := byte('M'), move[:]
	if skip {
		// A pass is a broker command, never a value supplied by a player.
		kind, payload = 'K', nil
	}
	frame := make([]byte, snapshotBytes)
	if err := r.exchange(kind, payload, 'F', frame); err != nil {
		return nil, err
	}
	phase := le.Uint32(frame[28:])
	if le.Uint32(frame) != seats || le.Uint32(frame[12:]) >= seats ||
		le.Uint32(frame[24:]) != uint32(r.layout) || phase < 4 || phase > 7 ||
		le.Uint32(frame[32:]) > 9*seats || le.Uint32(frame[36:]) > 2 {
		return nil, errors.New("invalid referee snapshot")
	}
	return frame, nil
}
