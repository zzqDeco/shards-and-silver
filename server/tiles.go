package main

import (
	"time"

	"shards-and-silver/relay/riichi"
)

// The room owner (floor.mu or league.mu) serializes events. The wall and
// concealed hands never enter a shared frame, including on replay/reconnect.
type tileTable struct {
	key                         byte
	g                           *riichi.Game
	readyAt, deadline, lastSent time.Time
	completed                   [seats]int32
	recap                       bool
	dirty                       bool
}

func dealTiles(key byte, now time.Time) *tileTable {
	t := &tileTable{key: key, g: riichi.New(), readyAt: now, completed: [seats]int32{25000, 25000, 25000, 25000}, dirty: true}
	t.deadline = now.Add(20 * time.Second)
	return t
}

func (t *tileTable) changed(serial, result uint32, now time.Time) {
	g := t.g
	t.dirty = true
	if g.Serial == serial && !g.IsDone() {
		return
	} // partial response
	t.readyAt = now
	if result != g.LastResult.Serial {
		for i, v := range g.Scores {
			t.completed[i] = int32(v)
		}
		if !g.IsDone() {
			t.recap = true
			t.readyAt = now.Add(3 * time.Second)
		}
	}
	window := 20 * time.Second
	if g.Phase == 'r' {
		window = 6 * time.Second
	}
	t.deadline = t.readyAt.Add(window)
}

func (t *tileTable) move(i int, b []byte, now time.Time) bool {
	if len(b) != moveBytes || le.Uint32(b) != uint32(i+1) || le.Uint32(b[4:]) != uint32(t.key) || le.Uint32(b[8:]) != 'J' {
		return false
	}
	g := t.g
	if g.IsDone() || now.Before(t.readyAt) || !now.Before(t.deadline) || le.Uint32(b[12:]) != g.Serial || g.Pending&(1<<i) == 0 {
		return true
	}
	s, r := g.Serial, g.LastResult.Serial
	if g.Apply(i, b[16], b[17]) != nil {
		return false
	}
	t.changed(s, r, now)
	return true
}

// A disconnected player never blocks unrelated turns or claims. Timeout
// discards the drawn tile (or a legal discard after calling) or declines a call.
func (t *tileTable) advance(peers [seats]*player, missing [seats]time.Time, now time.Time) {
	if t.recap && !now.Before(t.readyAt) {
		t.recap = false
		t.dirty = true
	}
	g := t.g
	serial, result := g.Serial, g.LastResult.Serial
	for i, p := range peers {
		if g.IsDone() || g.Pending&(1<<i) == 0 {
			continue
		}
		end := t.deadline
		if p == nil {
			start := t.readyAt
			if missing[i].After(start) {
				start = missing[i]
			}
			if stop := start.Add(turnWait); stop.Before(end) {
				end = stop
			}
		}
		if now.Before(end) {
			continue
		}
		if g.Timeout(i) == nil {
			t.changed(serial, result, now)
		}
		if g.Serial != serial {
			break
		}
	}
}

func (t *tileTable) publish(peers [seats]*player, now time.Time) {
	if !t.dirty && now.Sub(t.lastSent) < time.Second {
		return
	}
	t.dirty = false
	t.lastSent = now
	for i, p := range peers {
		if p == nil {
			continue
		}
		if t.g.IsDone() {
			p.control(t.packet(i, true, now))
		} else if cap(p.out)-len(p.out) > 4 {
			p.out <- t.packet(i, false, now)
		}
	}
}

func tenths(d time.Duration) uint16 {
	return uint16(max(0, (d+100*time.Millisecond-1)/(100*time.Millisecond)))
}

// MJ1. Length and offsets match src/riichi.zig. Only public rivers, melds,
// indicators, scores, hand counts and this player's own legal actions.
func (t *tileTable) packet(i int, final bool, now time.Time) []byte {
	g := t.g
	b := make([]byte, 512)
	copy(b, "MJ\x01")
	b[3] = t.key
	le.PutUint32(b[4:], g.Serial)
	b[8], b[9], b[10], b[11] = g.Phase, byte(g.Actor), byte(g.Dealer), byte(g.Hand)
	b[12], b[13], b[14], b[15], b[16] = byte(g.Honba), byte(g.Sticks), byte(g.Remaining), g.Last, 255
	if i == g.Actor && g.Phase == 'd' {
		b[16] = g.Draw
	}
	if g.Furiten(i) {
		b[17] = 1
	}
	b[23] = g.Offer
	b[20], b[21], b[22] = byte(i+1), g.LastResult.Kind, g.LastResult.Winners
	if final {
		b[8] = 'e'
		if !g.IsDone() {
			// A cutoff ranks the last completed scores. Do not display the
			// previous hand's winner and payments as a new win.
			b[21], b[22] = 0, 0
		}
	} else if now.Before(t.readyAt) {
		le.PutUint16(b[24:], tenths(t.readyAt.Sub(now)))
	} else {
		le.PutUint16(b[18:], tenths(t.deadline.Sub(now)))
		for n, a := range g.Actions(i) {
			b[288+2*n], b[289+2*n] = a.Kind, a.Tile
		}
	}
	for k := 84; k < 240; k++ {
		b[k] = 255
	}
	n := 84
	for id, count := range g.Hands[i] {
		if byte(id) == b[16] {
			count--
		}
		for range count {
			b[n] = byte(id)
			n++
		}
	}
	if b[16] != 255 {
		b[n] = b[16]
	}
	copy(b[98:103], g.Dora)
	for seat, v := range g.Scores {
		if final {
			v = int(t.completed[seat])
		}
		le.PutUint32(b[32+4*seat:], uint32(v))
		if !final || g.IsDone() {
			le.PutUint32(b[48+4*seat:], uint32(g.LastResult.Delta[seat]))
		}
		if g.Riichi[seat] {
			b[64+seat] = 1
		}
		b[68+seat] = byte(g.RiichiAt[seat])
		for _, v := range g.Hands[seat] {
			b[72+seat] += v
		}
		res := g.LastResult.Results[seat]
		b[76+seat], b[80+seat] = byte(res.Han), byte(res.Fu)
		for j, x := range g.Rivers[seat] {
			if g.Called[seat][j] {
				x |= 128
			}
			b[112+32*seat+j] = x
		}
		for j, m := range g.Melds[seat] {
			k := 240 + seat*12 + j*3
			b[k], b[k+1], b[k+2] = m.Kind, m.Tile, byte(m.From)
		}
	}
	return b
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
	if !t.g.IsDone() {
		f.timer.Reset(100 * time.Millisecond)
	}
}
