package main

import (
	"time"

	"shards-and-silver/relay/riichi"
)

type tileTable struct{ *riichi.Table }

func dealTiles(key byte, now time.Time) *tileTable {
	return &tileTable{riichi.Deal(key, now)}
}

func dealCasualTiles(peers [seats]*player, now time.Time) *tileTable {
	var keys [seats]byte
	for i, p := range peers {
		keys[i] = p.casualKey
	}
	return &tileTable{riichi.DealForSeats(keys, now)}
}

func (t *tileTable) advance(peers [seats]*player, missing [seats]time.Time, now time.Time) byte {
	var absent uint8
	for i, p := range peers {
		if p == nil {
			absent |= 1 << i
		}
	}
	return t.Advance(now, absent, missing, turnWait)
}

func (t *tileTable) publish(peers [seats]*player, now time.Time) {
	mask := t.DueMask(now)
	if mask == 0 {
		return
	}
	for i, p := range peers {
		if p == nil || mask&(1<<i) == 0 {
			continue
		}
		if t.Game.IsDone() {
			p.control(t.Packet(i, true, now))
		} else if cap(p.out)-len(p.out) > 4 {
			p.out <- t.Packet(i, false, now)
		}
	}
}

// Called under f.mu when a casual Riichi table finishes naturally.
// Sends the final MJ1 frames, closes the finished sockets cleanly, and
// immediately frees f.table so waiting queues are never locked out.
func (f *floor) finishTiles(t *tileTable, now time.Time) {
	if f.timer != nil {
		f.timer.Stop()
		f.timer = nil
	}
	f.tiles = nil
	t.Dirty = true
	t.DirtySeats = 0x0f
	t.publish(f.table, now)
	for i, seat := range f.table {
		if seat != nil {
			close(seat.out)
			f.table[i] = nil
		}
	}
	f.startWaiting()
}

// The casual broker owns one live table. Stop the timer with the last
// result or first departure. A stale callback cannot tick a later table.
func (f *floor) tickTiles(t *tileTable) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.tiles != t {
		return
	}
	now := time.Now()
	t.advance(f.table, [seats]time.Time{}, now)
	if t.Game.IsDone() {
		f.finishTiles(t, now)
		return
	}
	t.publish(f.table, now)
	f.timer.Reset(100 * time.Millisecond)
}
