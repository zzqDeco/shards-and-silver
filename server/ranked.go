package main

import (
	"context"
	"io"
	"log"
	"os/exec"
	"slices"
	"sync"
	"time"
)

// Ranked has its own seats and clock. No ranked connection has a host role.
type league struct {
	mu          sync.Mutex
	ctx         context.Context
	accounts    accounts
	book        *standings
	worker      string
	tick, grace time.Duration
	lines       [2][]*player
	active      *contest
	retry       *time.Timer
}

func newLeague(ctx context.Context, a accounts, book *standings, worker string) *league {
	return &league{ctx: ctx, accounts: a, book: book, worker: worker, tick: 50 * time.Millisecond, grace: 120 * time.Second}
}

type contest struct {
	layout       byte
	id           uint64
	ids          [seats]string
	offers       [seats]uint64
	peers        [seats]*player
	ready        [seats]bool
	pending      [seats][moveBytes]byte
	missingSince time.Time
	frame        []byte
	finished     time.Time
	receipt      receipt
}

// Called only after authenticating the player. A stale socket can still
// occupy the seat until its close arrives, so the client retries resume.
func (l *league) seatFor(id string) *activeSeat {
	l.mu.Lock()
	defer l.mu.Unlock()
	t := l.active
	if t == nil || t.id == 0 || !t.finished.IsZero() || t.expired(l.grace) {
		return nil
	}
	i := slices.Index(t.ids[:], id)
	if i < 0 {
		return nil
	}
	return &activeSeat{t.id, t.layout, i + 1}
}

func (l *league) queue(p *player, layout byte) bool {
	l.mu.Lock()
	defer l.mu.Unlock()
	if l.active != nil && slices.Contains(l.active.ids[:], p.account) {
		return false
	}
	for _, line := range l.lines {
		for _, other := range line {
			if other.account == p.account {
				return false
			}
		}
	}
	p.skill = l.book.lookup(p.account).MMR
	p.queued = time.Now()
	l.lines[layout] = append(l.lines[layout], p)
	l.match()
	return true
}

// Called under mu on changes and while search windows are widening.
func (l *league) match() {
	if l.active != nil || l.ctx.Err() != nil {
		return
	}
	now := time.Now()
	var group [seats]*player
	var layout byte
	for i, line := range l.lines {
		candidate := selectGroup(line, now)
		if candidate[0] != nil && (group[0] == nil || candidate[0].queued.Before(group[0].queued)) {
			layout, group = byte(i), candidate
		}
	}
	if group[0] != nil {
		l.lines[layout] = slices.DeleteFunc(l.lines[layout], func(p *player) bool { return slices.Contains(group[:], p) })
		t := &contest{layout: layout, peers: group}
		for i, q := range group {
			t.ids[i], t.offers[i], q.seat = q.account, q.offer, i+1
		}
		l.active = t
		go l.run(t)
	}
	for _, line := range l.lines {
		for _, p := range line {
			count := byte(1)
			for _, other := range line {
				if p != other && compatible(p, other, now) {
					count++
					if count == seats-1 {
						break
					}
				}
			}
			if len(p.out)+1 < cap(p.out) {
				p.out <- []byte{'W', count}
			}
		}
		if len(line) >= seats && l.active == nil && l.retry == nil {
			l.retry = time.AfterFunc(time.Second, func() {
				l.mu.Lock()
				defer l.mu.Unlock()
				l.retry = nil
				l.match()
			})
		}
	}
}

func (t *contest) welcome(i int) {
	msg := []byte{'S', byte(i + 1)}
	t.peers[i].out <- le.AppendUint64(msg, t.id)
}

func (l *league) resume(p *player, layout byte, id uint64) bool {
	l.mu.Lock()
	defer l.mu.Unlock()
	t := l.active
	if t == nil || id == 0 || t.id != id || t.layout != layout || t.expired(l.grace) {
		return false
	}
	i := slices.Index(t.ids[:], p.account)
	if i < 0 || t.peers[i] != nil {
		return false
	}
	p.seat = i + 1
	t.peers[i] = p
	t.welcome(i)
	if !slices.Contains(t.peers[:], nil) {
		t.missingSince = time.Time{}
		t.notify(0)
	} else {
		p.out <- []byte{'P', 1}
	}
	if t.frame != nil {
		t.sendFrame(i)
	}
	return true
}

func (t *contest) notify(paused byte) {
	for _, p := range t.peers {
		if p != nil {
			p.control([]byte{'P', paused})
		}
	}
}

// The league lock serializes producers. Only the socket writer can take
// packets out, so a receipt and its final snapshot can be admitted together.
func (p *player) control(packets ...[]byte) {
	if cap(p.out)-len(p.out) < len(packets) {
		// A blocked control stream uses the same seat-specific reconnect
		// path as a write timeout. Never stop the referee for one writer.
		p.stop()
		return
	}
	for _, packet := range packets {
		p.out <- packet
	}
}

func (l *league) leave(p *player) {
	l.mu.Lock()
	defer l.mu.Unlock()
	if p.seat == 0 {
		for i, line := range l.lines {
			if j := slices.Index(line, p); j >= 0 {
				l.lines[i] = slices.Delete(line, j, j+1)
				l.match()
				close(p.out)
				return
			}
		}
	} else if t := l.active; t != nil && t.peers[p.seat-1] == p {
		t.peers[p.seat-1] = nil
		close(p.out)
		if t.missingSince.IsZero() {
			t.missingSince = time.Now()
			if t.finished.IsZero() {
				t.notify(1)
			}
		}
	}
}

func (l *league) move(p *player, b []byte) bool {
	l.mu.Lock()
	defer l.mu.Unlock()
	t := l.active
	if t == nil || p.seat == 0 || t.peers[p.seat-1] != p || len(b) != moveBytes ||
		le.Uint32(b) != uint32(p.seat) || le.Uint32(b[4:]) != uint32(t.layout) ||
		!p.spend(len(b), time.Now()) {
		return false
	}
	i := p.seat - 1
	if le.Uint32(b[8:]) != 4 || !t.finished.IsZero() {
		return true
	}
	t.ready[i] = true
	// Readiness is separate from consent to shoot. Only sample gestures for
	// the turn actually displayed by the referee, never a guessed future turn.
	if t.frame != nil && t.missingSince.IsZero() && le.Uint32(t.frame[12:]) == uint32(i) &&
		le.Uint32(t.frame[28:]) == 4 && le.Uint32(t.frame[32:]) == le.Uint32(b[12:]) &&
		le.Uint32(t.frame[36:]) == le.Uint32(b[16:]) {
		copy(t.pending[i][:], b)
	}
	return true
}

func (t *contest) expired(grace time.Duration) bool {
	return !t.missingSince.IsZero() && time.Since(t.missingSince) >= grace
}

func (t *contest) sendFrame(i int) {
	p := t.peers[i]
	if p == nil {
		return
	}
	// Snapshots are self-contained. Skip this tick for a lagging seat,
	// reserving room for pause, resume, a receipt and the final snapshot.
	const controlSlots = 4
	if t.finished.IsZero() && cap(p.out)-len(p.out) <= controlSlots {
		return
	}
	frame := slices.Clone(t.frame)
	le.PutUint32(frame[roleOffset:], uint32(i+1))
	if !t.finished.IsZero() {
		msg := le.AppendUint32([]byte{'T'}, t.receipt.Before[i].LP)
		msg = le.AppendUint32(msg, t.receipt.After[i].LP)
		msg = le.AppendUint32(msg, t.receipt.After[i].Played)
		if p.detailed {
			msg = append(msg, t.receipt.Forfeits)
			msg = le.AppendUint32(msg, uint32(t.receipt.Awards[i]))
		} else if t.receipt.Forfeits != 0 {
			// Old clients would name the highest-scoring forfeiter as winner.
			p.control([]byte{'D'})
			return
		}
		p.control(msg, frame)
		return
	}
	p.out <- frame
}

func (l *league) run(t *contest) {
	var id uint64
	defer func() {
		if id != 0 && t.finished.IsZero() {
			if err := l.book.cancel(id); err != nil {
				log.Print("ranked refund pending, reload durable state before reopening")
			}
		}
		l.mu.Lock()
		defer l.mu.Unlock()
		for _, p := range t.peers {
			if p != nil {
				if t.finished.IsZero() {
					p.control([]byte{'D'})
				}
				close(p.out)
			}
		}
		l.active = nil
		l.match()
	}()
	ctx, cancel := context.WithTimeout(l.ctx, 30*time.Minute)
	defer cancel()
	cmd := exec.CommandContext(ctx, l.worker)
	input, err := cmd.StdinPipe()
	if err != nil {
		return
	}
	output, err := cmd.StdoutPipe()
	if err != nil {
		return
	}
	if err = cmd.Start(); err != nil {
		return
	}
	defer func() { input.Close(); cancel(); cmd.Wait() }()
	if _, err = input.Write([]byte{t.layout}); err != nil {
		return
	}
	id, err = l.book.allocate()
	if err != nil || l.accounts.authorize(ctx, id, t.layout, t.ids, t.offers) != nil {
		return
	}
	l.mu.Lock()
	if slices.Contains(t.peers[:], nil) {
		l.mu.Unlock()
		return
	}
	t.id = id
	for i := range t.peers {
		t.welcome(i)
	}
	l.mu.Unlock()

	ticker := time.NewTicker(l.tick)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		}
		l.mu.Lock()
		if !t.finished.IsZero() {
			done := time.Since(t.finished) >= l.grace || t.peers == [seats]*player{}
			l.mu.Unlock()
			if done {
				return
			}
			continue
		}
		var lost byte
		if t.expired(l.grace) {
			for i, p := range t.peers {
				if p == nil {
					lost |= 1 << i
				}
			}
			if lost == (1<<seats)-1 {
				l.mu.Unlock()
				return
			}
		} else if !t.missingSince.IsZero() || slices.Contains(t.ready[:], false) {
			l.mu.Unlock()
			continue
		}
		var move [moveBytes]byte
		var frame []byte
		if lost != 0 {
			// The last completed rounds are already in the referee scores.
			// Never advance a shot after disconnection.
			frame = slices.Clone(t.frame)
		} else if t.frame != nil {
			i := le.Uint32(t.frame[12:])
			move = t.pending[i]
			t.pending[i] = [moveBytes]byte{}
		}
		l.mu.Unlock()
		if frame == nil {
			// Also provides a valid zero-score board if a player never
			// completed the entrance and no simulation tick has run.
			if _, err = input.Write(move[:]); err != nil {
				return
			}
			frame = make([]byte, snapshotBytes)
			if _, err = io.ReadFull(output, frame); err != nil {
				return
			}
		}
		if lost != 0 {
			le.PutUint32(frame[28:], 7)
			clear(frame[40:64])                 // gesture
			clear(frame[116:132])               // phase time, impact and drop
			clear(frame[snapshotBytes-8*36-4:]) // contact count and events
		}
		var final receipt
		if le.Uint32(frame[28:]) == 7 {
			r := result{Players: t.ids}
			for i := range r.Scores {
				r.Scores[i] = le.Uint32(frame[64+4*i:])
			}
			final, err = l.book.settle(id, r, lost)
			if err != nil {
				return
			}
		}
		l.mu.Lock()
		t.frame = frame
		if le.Uint32(frame[28:]) == 7 {
			t.receipt = final
			t.finished = time.Now()
		}
		for i := range t.peers {
			t.sendFrame(i)
		}
		l.mu.Unlock()
	}
}
