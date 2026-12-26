// Package main embeds the same East match and per-seat encoder as the online
// dealer. Only the game thread drives it, with at most one local table.
package main

import "C"
import (
	"sync"
	"time"
	"unsafe"

	"shards-and-silver/relay/riichi"
)

const defaultCourtKey byte = 2

var (
	mu       sync.Mutex
	match    *riichi.Table
	doneSent bool
)

func validCourtKey(key byte) byte {
	if key == 2 || key == 3 {
		return key
	}
	return defaultCourtKey
}

func dealAt(key byte, now time.Time) {
	mu.Lock()
	defer mu.Unlock()
	match = riichi.Deal(validCourtKey(key), now)
	doneSent = false
}

func closeMatch() {
	mu.Lock()
	defer mu.Unlock()
	match = nil
	doneSent = false
}

func applyAt(seat byte, move []byte, now time.Time) int {
	if seat >= 4 || len(move) != riichi.MoveBytes {
		return 0
	}
	mu.Lock()
	defer mu.Unlock()
	if match != nil && match.Move(int(seat), move, now) {
		return 1
	}
	return 0
}

func pollAt(frames []byte, now time.Time) int {
	if len(frames) < 4*riichi.FrameBytes {
		return 0
	}
	mu.Lock()
	defer mu.Unlock()
	if match == nil || doneSent {
		return 0
	}
	match.Advance(now, 0, [4]time.Time{}, 0)
	mask := match.DueMask(now)
	// The C ABI returns all four seat frames together; suppress partial
	// Phase 'r' replies so opponents cannot observe when others answer.
	if mask != 0x0f {
		return 0
	}
	done := match.Game.IsDone()
	for i := range 4 {
		copy(frames[i*riichi.FrameBytes:(i+1)*riichi.FrameBytes], match.Packet(i, done, now))
	}
	if done {
		doneSent = true
	}
	return 1
}

// Go wrappers around the C exports so unit tests can exercise nil-pointer
// and bounds checks without importing "C" in _test.go files.
func callEastDeal(key byte) { east_deal(C.uchar(key)) }
func callEastClose()        { east_close() }
func callEastApply(seat byte, move *byte) int {
	return int(east_apply(C.uchar(seat), (*C.uchar)(unsafe.Pointer(move))))
}
func callEastPoll(out *byte) int {
	return int(east_poll((*C.uchar)(unsafe.Pointer(out))))
}

//export east_deal
func east_deal(key C.uchar) {
	dealAt(byte(key), time.Now())
}

//export east_close
func east_close() {
	closeMatch()
}

// The game supplies a fixed-size move. The seat comes from the accepted TCP
// socket, independent of the role in the message. No native pointers escape.
//
//export east_apply
func east_apply(seat C.uchar, move *C.uchar) C.int {
	if move == nil || seat >= 4 {
		return 0
	}
	return C.int(applyAt(byte(seat), unsafe.Slice((*byte)(unsafe.Pointer(move)), riichi.MoveBytes), time.Now()))
}

//export east_poll
func east_poll(out *C.uchar) C.int {
	if out == nil {
		return 0
	}
	return C.int(pollAt(unsafe.Slice((*byte)(unsafe.Pointer(out)), 4*riichi.FrameBytes), time.Now()))
}

func main() {}
