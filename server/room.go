package main

import (
	"encoding/binary"
	"log"
	"slices"
	"sync"
	"time"
)

// The relay forwards the same little-endian packets used at the LAN table.
// Only the first seat simulates physics. The broker owns membership and routes.
const (
	seats       = 4
	frameBudget = 120 << 10 // payload bytes per second in each direction per table
)

type player struct {
	casualKey byte // the original key expected in this client's private tile frames
	detailed  bool // opt in to prize and forfeit fields in a ranked receipt
	riichi    bool // server-simulated casual Riichi seat (no host snapshot budget)
	queued    time.Time
	skill     float64
	account   string
	offer     uint64
	out       chan []byte
	stop      func()
	seat      int // 0 while queued, 1 for the host, 2 to 4 for guests
	credit    float64
	updated   time.Time
}

type floor struct {
	mu      sync.Mutex
	lines   [tableCount][]*player
	tiles   *tileTable
	timer   *time.Timer
	table   [seats]*player
	started time.Time
	bytes   int64
}

// No network I/O under mu. All sends and closes of out are serialized here.
func (f *floor) join(p *player, layout byte) bool {
	f.mu.Lock()
	defer f.mu.Unlock()
	if !casualTable(layout) || f.table[0] != nil {
		return false
	}
	p.casualKey = layout
	matchKey := tableInfo(layout).matchKey
	line := &f.lines[matchKey]
	*line = append(*line, p)
	if len(*line) < seats {
		announce(*line)
		return true
	}
	f.start(matchKey)
	return true
}

func (f *floor) start(layout byte) {
	line := &f.lines[layout]
	f.started = time.Now()
	f.bytes = 0
	riichi := isRiichi(layout)
	for i, seat := range (*line)[:seats] {
		f.table[i] = seat
		seat.seat = i + 1
		seat.riichi = riichi
		seat.out <- []byte{'S', byte(i + 1)}
	}
	*line = (*line)[seats:]
	if len(*line) == 0 {
		*line = nil
	} else {
		announce(*line)
	}
	if riichi {
		table := dealCasualTiles(f.table, f.started)
		f.tiles = table
		table.publish(f.table, f.started)
		f.timer = time.AfterFunc(100*time.Millisecond, func() { f.tickTiles(table) })
	}
}

func (f *floor) startWaiting() {
	if f.table[0] != nil {
		return
	}
	for layout := range byte(tableCount) {
		if len(f.lines[layout]) >= seats {
			f.start(layout)
			return
		}
	}
}

func announce(line []*player) {
	for _, p := range line {
		// Reserve one slot for the seating message even under frequent joins.
		if len(p.out)+1 < cap(p.out) {
			p.out <- []byte{'W', byte(len(line))}
		}
	}
}

func (f *floor) leave(p *player) {
	f.mu.Lock()
	if p.seat == 0 {
		for i, line := range f.lines {
			if j := slices.Index(line, p); j >= 0 {
				f.lines[i] = slices.Delete(line, j, j+1)
				announce(f.lines[i])
				close(p.out)
				break
			}
		}
	} else if f.table[p.seat-1] == p {
		if f.timer != nil {
			f.timer.Stop()
			f.tiles, f.timer = nil, nil
		}
		for i, seat := range f.table {
			close(seat.out)
			f.table[i] = nil
		}
		elapsed, n := time.Since(f.started), f.bytes
		f.mu.Unlock()
		log.Printf("table closed, %d bytes forwarded in %.2fs (%.1f kbit/s payload)", n, elapsed.Seconds(), float64(n)*0.008/elapsed.Seconds())
		return
	}
	f.mu.Unlock()
}

func (p *player) spend(n int, now time.Time) bool {
	rate := float64(frameBudget / 16)
	if p.seat == 1 && p.account == "" && !p.riichi {
		rate *= 16 - (seats - 1)
	}
	p.credit = min(rate/2, p.credit+now.Sub(p.updated).Seconds()*rate)
	p.updated = now
	p.credit -= float64(n)
	return p.credit >= 0
}

func (f *floor) forward(p *player, b []byte) bool {
	f.mu.Lock()
	defer f.mu.Unlock()
	if p.seat == 0 || f.table[p.seat-1] != p || !p.spend(len(b), time.Now()) {
		return false
	}
	if t := f.tiles; t != nil {
		now := time.Now()
		if !t.Move(p.seat-1, b, now) {
			return false
		}
		if t.Game.IsDone() {
			f.finishTiles(t, now)
			return true
		}
		if t.Dirty {
			t.publish(f.table, now)
		}
		return true
	}
	to := 1
	if p.seat == 1 {
		if len(b) != snapshotBytes {
			return false
		}
		to = int(binary.LittleEndian.Uint32(b[roleOffset:]))
		if to < 2 || to > seats {
			return false
		}
	} else if len(b) != moveBytes || binary.LittleEndian.Uint32(b) != uint32(p.seat) {
		return false
	}
	select {
	case f.table[to-1].out <- b:
		f.bytes += int64(len(b))
		return true
	default:
		// Full snapshots supersede one another and guests retry moves
		// until the serial advances. A slow receiver is not a sender
		// violation. The socket writer still enforces its own deadline.
		return true
	}
}
