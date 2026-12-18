// Package main embeds the same East match and per-seat encoder as the online
// dealer. Only the game thread drives it, with at most one local table.
package main

import "C"
import (
	"time"
	"unsafe"

	"shards-and-silver/relay/riichi"
)

var match *riichi.Table

//export east_deal
func east_deal(key C.uchar) {
	match = riichi.Deal(byte(key), time.Now())
}

//export east_close
func east_close() { match = nil }

// The game supplies a fixed-size move. The seat comes from the accepted TCP
// socket, independent of the role in the message. No native pointers escape.
//
//export east_apply
func east_apply(seat C.uchar, move *C.uchar) C.int {
	if match != nil && match.Move(int(seat), unsafe.Slice((*byte)(unsafe.Pointer(move)), riichi.MoveBytes), time.Now()) {
		return 1
	}
	return 0
}

//export east_poll
func east_poll(out *C.uchar) C.int {
	if match == nil {
		return 0
	}
	now := time.Now()
	match.Advance(now, 0, [4]time.Time{}, 0)
	if !match.Due(now) {
		return 0
	}
	frames := unsafe.Slice((*byte)(unsafe.Pointer(out)), 4*riichi.FrameBytes)
	for i := range 4 {
		copy(frames[i*riichi.FrameBytes:], match.Packet(i, match.Game.IsDone(), now))
	}
	return 1
}

func main() {}
