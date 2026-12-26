package main

import (
	"encoding/binary"
	"sync"
	"testing"
	"time"

	"shards-and-silver/relay/riichi"
)

func TestLanhostNilAndBoundsSafety(t *testing.T) {
	defer callEastClose()
	callEastClose()

	var frames [4 * riichi.FrameBytes]byte
	var move [riichi.MoveBytes]byte
	if callEastPoll(nil) != 0 {
		t.Fatal("east_poll accepted nil pointer")
	}
	if callEastPoll(&frames[0]) != 0 {
		t.Fatal("east_poll succeeded before deal")
	}
	if callEastApply(0, nil) != 0 {
		t.Fatal("east_apply accepted nil pointer")
	}
	if callEastApply(4, &move[0]) != 0 {
		t.Fatal("east_apply accepted out-of-range seat")
	}
	if callEastApply(0, &move[0]) != 0 {
		t.Fatal("east_apply succeeded before deal")
	}

	callEastDeal(2)
	if callEastApply(0, nil) != 0 || callEastApply(4, &move[0]) != 0 || callEastApply(255, &move[0]) != 0 {
		t.Fatal("east_apply accepted nil or invalid seat after deal")
	}
	if callEastPoll(nil) != 0 {
		t.Fatal("east_poll accepted nil after deal")
	}
	if callEastPoll(&frames[0]) != 1 {
		t.Fatal("initial east_poll failed")
	}
	if string(frames[:3]) != "MJ\x01" || frames[3] != 2 {
		t.Fatalf("unexpected initial frame header: %x", frames[:4])
	}
}

func TestLanhostKeyValidationAndLifecycle(t *testing.T) {
	defer closeMatch()
	t0 := time.Now()
	frames := make([]byte, 4*riichi.FrameBytes)

	for _, tc := range []struct {
		in, want byte
	}{
		{2, 2},
		{3, 3},
		{0, defaultCourtKey},
		{1, defaultCourtKey},
		{99, defaultCourtKey},
		{255, defaultCourtKey},
	} {
		dealAt(tc.in, t0)
		if got := pollAt(frames, t0); got != 1 {
			t.Fatalf("key %d: initial poll = %d, want 1", tc.in, got)
		}
		for seat := range 4 {
			pkt := frames[seat*riichi.FrameBytes : (seat+1)*riichi.FrameBytes]
			if string(pkt[:3]) != "MJ\x01" || pkt[3] != tc.want || pkt[20] != byte(seat+1) {
				t.Fatalf("key %d seat %d: got key=%d role=%d", tc.in, seat, pkt[3], pkt[20])
			}
		}
		// Immediately polling again before 1s returns 0.
		if got := pollAt(frames, t0.Add(500*time.Millisecond)); got != 0 {
			t.Fatalf("key %d: redundant poll returned %d", tc.in, got)
		}
		// 1 Hz countdown refresh emits again at +1s.
		if got := pollAt(frames, t0.Add(time.Second)); got != 1 {
			t.Fatalf("key %d: 1s poll = %d, want 1", tc.in, got)
		}
	}

	// Play a complete East match via applyAt/pollAt and verify post-done polling stops.
	dealAt(3, t0)
	now := t0
	if pollAt(frames, now) != 1 {
		t.Fatal("initial poll failed")
	}
	var finished bool
	for step := range 4000 {
		if frames[8] == 'e' {
			finished = true
			break
		}
		moved := false
		for seat := range 4 {
			pkt := frames[seat*riichi.FrameBytes : (seat+1)*riichi.FrameBytes]
			if pkt[288] == 0 {
				continue
			}
			var cmd [riichi.MoveBytes]byte
			cmd[0] = byte(seat + 1)
			cmd[4] = 3
			cmd[8] = 'J'
			copy(cmd[12:16], pkt[4:8])
			cmd[16], cmd[17] = pkt[288], pkt[289]
			if applyAt(byte(seat), cmd[:], now) != 1 {
				t.Fatalf("step %d seat %d: legal move rejected", step, seat)
			}
			moved = true
		}
		if !moved {
			// Advance past 3s recap window if present.
			now = now.Add(3 * time.Second)
		} else {
			now = now.Add(10 * time.Millisecond)
		}
		for pollAt(frames, now) == 0 {
			now = now.Add(time.Second)
		}
	}
	if !finished {
		t.Fatal("match did not reach IsDone")
	}
	for seat := range 4 {
		pkt := frames[seat*riichi.FrameBytes : (seat+1)*riichi.FrameBytes]
		if pkt[8] != 'e' || binary.LittleEndian.Uint32(pkt[4:8]) == 0 {
			t.Fatalf("seat %d missing final frame", seat)
		}
	}
	// After the final frame is delivered, pollAt must stop emitting 1 Hz frames.
	for _, delta := range []time.Duration{0, time.Second, 5 * time.Second, 30 * time.Second} {
		if got := pollAt(frames, now.Add(delta)); got != 0 {
			t.Fatalf("post-done poll at +%v returned %d, want 0", delta, got)
		}
	}
	closeMatch()
	if pollAt(frames, now.Add(time.Minute)) != 0 {
		t.Fatal("poll succeeded after close")
	}
}

func TestLanhostConcurrentRace(t *testing.T) {
	defer callEastClose()
	callEastDeal(2)
	var wg sync.WaitGroup
	for g := range 4 {
		wg.Add(1)
		go func(id int) {
			defer wg.Done()
			var frames [4 * riichi.FrameBytes]byte
			var move [riichi.MoveBytes]byte
			for i := range 50 {
				switch (id + i) % 4 {
				case 0:
					callEastPoll(&frames[0])
				case 1:
					callEastApply(byte(i%5), &move[0])
				case 2:
					callEastDeal(byte(2 + i%2))
				case 3:
					callEastClose()
				}
			}
		}(g)
	}
	wg.Wait()
}
