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

func (t *tileTable) advance(peers [seats]*player, missing [seats]time.Time, now time.Time) {
	var absent uint8
	for i, p := range peers {
		if p == nil {
			absent |= 1 << i
		}
	}
	t.Advance(now, absent, missing, turnWait)
}

func (t *tileTable) publish(peers [seats]*player, now time.Time) {
	if !t.Due(now) {
		return
	}
	for i, p := range peers {
		if p == nil {
			continue
		}
		if t.Game.IsDone() {
			p.control(t.Packet(i, true, now))
		} else if cap(p.out)-len(p.out) > 4 {
			p.out <- t.Packet(i, false, now)
		}
	}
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
	t.publish(f.table, now)
	if !t.Game.IsDone() {
		f.timer.Reset(100 * time.Millisecond)
	}
}
