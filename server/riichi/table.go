package riichi

import (
	"encoding/binary"
	"time"
)

const (
	MoveBytes  = 44
	FrameBytes = 512
	turnWindow = 20 * time.Second
	callWindow = 10 * time.Second
)

var le = binary.LittleEndian

// Table handles a single match. The owner serializes events. The wall and
// concealed hands never enter a shared frame, including on replay/reconnect.
type Table struct {
	keys                        [4]byte
	Game                        *Game
	readyAt, deadline, lastSent time.Time
	Completed                   [4]int32
	recap                       bool
	Dirty                       bool
	DirtySeats                  byte
}

func Deal(key byte, now time.Time) *Table {
	return DealForSeats([4]byte{key, key, key, key}, now)
}

// DealForSeats keeps each casual client's original wire key for the entire
// hand. The lobby has already grouped compatible keys into one queue.
func DealForSeats(keys [4]byte, now time.Time) *Table {
	t := &Table{keys: keys, Game: New(), readyAt: now, Completed: [4]int32{25000, 25000, 25000, 25000}, Dirty: true, DirtySeats: 0x0f}
	t.deadline = now.Add(turnWindow)
	return t
}

func (t *Table) changed(actor int, serial, result uint32, now time.Time) {
	g := t.Game
	t.Dirty = true
	if g.Serial == serial && !g.IsDone() {
		// Partial Phase 'r' reply: only refresh the replying seat so
		// opponents cannot observe when others answer a claim prompt.
		t.DirtySeats |= 1 << actor
		return
	}
	t.DirtySeats = 0x0f
	t.readyAt = now
	if result != g.LastResult.Serial {
		for i, v := range g.Scores {
			t.Completed[i] = int32(v)
		}
		if !g.IsDone() {
			t.recap = true
			t.readyAt = now.Add(3 * time.Second)
		}
	}
	window := turnWindow
	if g.Phase == 'r' {
		window = callWindow
	}
	t.deadline = t.readyAt.Add(window)
}

func (t *Table) Move(i int, b []byte, now time.Time) bool {
	if i < 0 || i >= 4 || len(b) != MoveBytes || le.Uint32(b) != uint32(i+1) || le.Uint32(b[4:]) != uint32(t.keys[i]) || le.Uint32(b[8:]) != 'J' {
		return false
	}
	g := t.Game
	if g.IsDone() || now.Before(t.readyAt) || !now.Before(t.deadline) || le.Uint32(b[12:]) != g.Serial || g.Pending&(1<<i) == 0 {
		return true
	}
	s, r := g.Serial, g.LastResult.Serial
	if g.Apply(i, b[16], b[17]) != nil {
		return false
	}
	t.changed(i, s, r, now)
	return true
}

// A disconnected player never blocks unrelated turns or claims. Timeout
// discards the drawn tile (or a legal discard after calling) or declines a call.
// Returns the bitmask of connected seats whose turn timer ('d' phase) expired.
func (t *Table) Advance(now time.Time, absent uint8, missing [4]time.Time, turnWait time.Duration) (timedOut byte) {
	if t.recap && !now.Before(t.readyAt) {
		t.recap = false
		t.Dirty = true
		t.DirtySeats = 0x0f
	}
	g := t.Game
	serial, result := g.Serial, g.LastResult.Serial
	for i := range 4 {
		if g.IsDone() || g.Pending&(1<<i) == 0 {
			continue
		}
		end := t.deadline
		if absent&(1<<i) != 0 {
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
		phase := g.Phase
		if g.Timeout(i) == nil {
			if phase == 'd' && absent&(1<<i) == 0 {
				timedOut |= 1 << i
			}
			t.changed(i, serial, result, now)
		}
		if g.Serial != serial {
			break
		}
	}
	return timedOut
}

func tenths(d time.Duration) uint16 {
	return uint16(max(0, (d+100*time.Millisecond-1)/(100*time.Millisecond)))
}

// MJ1. Length and offsets match src/zig. Only public rivers, melds,
// indicators, scores, hand counts and this player's own legal actions.
func (t *Table) Packet(i int, final bool, now time.Time) []byte {
	g := t.Game
	b := make([]byte, FrameBytes)
	copy(b, "MJ\x01")
	b[3] = t.keys[i]
	le.PutUint32(b[4:], g.Serial)
	b[8], b[9], b[10], b[11] = g.Phase, byte(g.Actor), byte(g.Dealer), byte(g.Hand)
	b[12], b[13], b[14], b[15], b[16] = byte(min(max(g.Honba, 0), 255)), byte(min(max(g.Sticks, 0), 255)), byte(g.Remaining), g.Last, NoTile
	if !final && i == g.Actor && g.Phase == 'd' {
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
		if g.Phase == 'r' {
			b[26] = byte(callWindow / time.Second) // Full scale for the recipient's timer, even on reconnect.
		}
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
			v = int(t.Completed[seat])
		}
		le.PutUint32(b[32+4*seat:], uint32(v))
		if !final || g.IsDone() {
			le.PutUint32(b[48+4*seat:], uint32(g.LastResult.Delta[seat]))
			res := g.LastResult.Results[seat]
			b[28+seat] = byte(min(max(res.Yakuman, 0), 255))
			b[76+seat], b[80+seat] = byte(min(max(res.Han, 0), 255)), byte(min(max(res.Fu, 0), 255))
		}
		if g.Riichi[seat] {
			b[64+seat] = 1
		}
		b[68+seat] = byte(g.RiichiAt[seat])
		for _, v := range g.Hands[seat] {
			b[72+seat] += v
		}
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

// DueMask returns the bitmask of seats due for a packet, coalescing moves and
// refreshing all seats' countdowns once per second without delaying 1 Hz ticks
// when a single seat sends a partial Phase 'r' reply.
func (t *Table) DueMask(now time.Time) byte {
	mask := t.DirtySeats
	if t.Dirty && mask == 0 {
		mask = 0x0f
	}
	if now.Sub(t.lastSent) >= time.Second {
		mask = 0x0f
	}
	if mask == 0 {
		return 0
	}
	t.Dirty = false
	t.DirtySeats = 0
	if mask == 0x0f {
		t.lastSent = now
	}
	return mask
}

// Due coalesces moves and refreshes the countdown once per second.
func (t *Table) Due(now time.Time) bool {
	return t.DueMask(now) != 0
}
