package main

import (
	"context"
	"log"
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
	line        []*player
	pick        func() byte
	active      *contest
	results     map[uint64]*contest
	running     sync.WaitGroup
	retry       *time.Timer
}

func newLeague(ctx context.Context, a accounts, book *standings, worker string) *league {
	return &league{
		ctx: ctx, pick: pickRankedTable, accounts: a, book: book, worker: worker, tick: 50 * time.Millisecond, grace: 120 * time.Second,
		results: make(map[uint64]*contest),
	}
}

// Call after cancelling l.ctx. Match creation and WaitGroup.Add both happen
// under mu, so the lock also covers a match that just passed the context check.
func (l *league) wait() {
	l.mu.Lock()
	if l.retry != nil {
		l.retry.Stop()
	}
	l.mu.Unlock()
	l.running.Wait()
	l.mu.Lock()
	defer l.mu.Unlock()
	for _, t := range l.results {
		t.expiry.Stop()
		l.forget(t)
	}
}

// Count a missed turn only after its owner has had five seconds to return.
// The separate, cumulative reconnect budget still runs during other turns.
const (
	turnWait                   = 5 * time.Second
	crestTurnGrace             = 45 * time.Second
	maxConsecutiveTurnTimeouts = 3
	maxTotalTurnTimeouts       = 6
)

type contest struct {
	tiles               *tileTable
	layout              byte
	id                  uint64 // zero until all offers are authorized and all four sockets remain
	ids                 [seats]string
	offers              [seats]uint64
	peers               [seats]*player
	ready               [seats]bool
	pending             [seats][moveBytes]byte
	missingSince        [seats]time.Time
	missingUsed         [seats]time.Duration
	consecutiveTimeouts [seats]int
	totalTimeouts       [seats]int
	pausedAt            time.Time // set only while waiting for the current aiming seat
	deadline            time.Time
	wake                chan struct{}
	frame               []byte
	closing             bool // no more play while settling or refunding outside the lock
	finished            time.Time
	receipt             receipt
	expiry              *time.Timer
}

// An authenticated client may need a socket for the game or a final receipt.
// No game can be resumed from the receipt cache.
func (l *league) admitted(id string) bool {
	l.mu.Lock()
	defer l.mu.Unlock()
	if t := l.active; t != nil && t.id != 0 && slices.Contains(t.ids[:], id) {
		return true
	}
	for _, t := range l.results {
		if i := slices.Index(t.ids[:], id); i >= 0 && t.receipt.Forfeits&(1<<i) == 0 && time.Since(t.finished) < l.grace {
			return true
		}
	}
	return false
}

// A login hint is only for live play, never a completed match.
func (l *league) seatFor(id string) *activeSeat {
	l.mu.Lock()
	defer l.mu.Unlock()
	t := l.active
	if t == nil || t.id == 0 || t.closing || t.forfeits(time.Now(), l.grace) != 0 {
		return nil
	}
	i := slices.Index(t.ids[:], id)
	if i < 0 {
		return nil
	}
	return &activeSeat{t.id, t.layout, i + 1}
}

func (l *league) queue(p *player) bool {
	// A journal sync can block lookup. Keep it off the referee clock.
	skill := l.book.lookup(p.account).MMR
	l.mu.Lock()
	defer l.mu.Unlock()
	if l.ctx.Err() != nil || l.active != nil && slices.Contains(l.active.ids[:], p.account) {
		return false
	}
	for _, other := range l.line {
		if other.account == p.account {
			return false
		}
	}
	p.skill = skill
	p.queued = time.Now()
	l.line = append(l.line, p)
	l.match()
	return true
}

// Called under mu on changes and while search windows are widening.
func (l *league) match() {
	if l.active != nil || l.ctx.Err() != nil {
		return
	}
	now := time.Now()
	group := selectGroup(l.line, now)
	if group[0] != nil {
		layout := l.pick()
		l.line = slices.DeleteFunc(l.line, func(p *player) bool { return slices.Contains(group[:], p) })
		t := &contest{layout: layout, peers: group, wake: make(chan struct{}, 1)}
		for i, q := range group {
			t.ids[i], t.offers[i], q.seat = q.account, q.offer, i+1
		}
		l.active = t
		l.running.Add(1)
		go l.run(t)
	}
	line := l.line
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

func (t *contest) welcome(i int) {
	msg := []byte{'S', byte(i + 1)}
	t.peers[i].out <- append(le.AppendUint64(msg, t.id), t.layout)
}

// An occupied socket or an in-flight commit is retryable. Unknown, expired
// and forfeited seats cannot be reclaimed.
func (l *league) resume(p *player, layout byte, id uint64) (joined, retry bool) {
	l.mu.Lock()
	defer l.mu.Unlock()
	now := time.Now()
	t := l.active
	if t == nil || t.id != id {
		t = l.results[id]
	}
	if t == nil || id == 0 || t.layout != layout || l.ctx.Err() != nil {
		return false, false
	}
	i := slices.Index(t.ids[:], p.account)
	if i < 0 {
		return false, false
	}
	replay := !t.finished.IsZero()
	if replay {
		if now.Sub(t.finished) >= l.grace || t.receipt.Forfeits&(1<<i) != 0 {
			return false, false
		}
	} else if t.closing || t.forfeits(now, l.grace) != 0 {
		return false, true
	}
	if t.peers[i] != nil {
		return false, true
	}
	p.seat = i + 1
	t.peers[i] = p
	t.welcome(i)
	if !replay {
		t.missingUsed[i] += now.Sub(t.missingSince[i])
		t.missingSince[i] = time.Time{}
		if !t.pausedAt.IsZero() && int(le.Uint32(t.frame[12:])) == i && now.Sub(t.pausedAt) < turnWait {
			t.deadline = t.deadline.Add(now.Sub(t.pausedAt))
			t.pausedAt = time.Time{}
			t.notify(0)
		} else if !t.pausedAt.IsZero() {
			p.control([]byte{'P', 1})
		}
	}
	if t.frame != nil || t.tiles != nil {
		t.sendFrame(i)
	}
	return true, false
}

func (t *contest) recordTurnTimeouts(timedOut byte) (lost byte) {
	for i := range seats {
		if timedOut&(1<<i) != 0 {
			t.consecutiveTimeouts[i]++
			t.totalTimeouts[i]++
			if t.consecutiveTimeouts[i] >= maxConsecutiveTurnTimeouts || t.totalTimeouts[i] >= maxTotalTurnTimeouts {
				lost |= 1 << i
			}
		}
	}
	return lost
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
		if p.stop != nil {
			p.stop()
		}
		return
	}
	for _, packet := range packets {
		p.out <- packet
	}
}

// A client still viewing results may overlap the next table, even with
// the same account and seat. Route by the exact socket under the league lock.
func (l *league) tableFor(p *player) *contest {
	if p.seat < 1 || p.seat > seats {
		return nil
	}
	if t := l.active; t != nil && t.peers[p.seat-1] == p {
		return t
	}
	for _, t := range l.results {
		if t.peers[p.seat-1] == p {
			return t
		}
	}
	return nil
}

func (l *league) leave(p *player) {
	l.mu.Lock()
	defer l.mu.Unlock()
	if p.seat == 0 {
		if j := slices.Index(l.line, p); j >= 0 {
			l.line = slices.Delete(l.line, j, j+1)
			l.match()
			close(p.out)
		}
		return
	}
	t := l.tableFor(p)
	if t == nil {
		return
	}
	i := p.seat - 1
	t.peers[i] = nil
	close(p.out)
	if t.id == 0 || t.closing {
		return
	}
	t.missingSince[i] = time.Now()
	// A submitted release belongs to the referee, even if its sender drops.
	// Discard only the departing seat's uncommitted drag.
	if le.Uint32(t.pending[i][40:]) != 1 {
		t.pending[i] = [moveBytes]byte{}
	}
}

func (l *league) move(p *player, b []byte) bool {
	l.mu.Lock()
	defer l.mu.Unlock()
	t := l.tableFor(p)
	now := time.Now()
	if t == nil || len(b) != moveBytes ||
		le.Uint32(b) != uint32(p.seat) || le.Uint32(b[4:]) != uint32(t.layout) ||
		!p.spend(len(b), now) {
		return false
	}
	if t.tiles != nil {
		if t.id == 0 || t.closing || t.tiles.Game.IsDone() || t.forfeits(now, l.grace) != 0 {
			return true
		}
		prevSerial, prevPending := t.tiles.Game.Serial, t.tiles.Game.Pending
		if !t.tiles.Move(p.seat-1, b, now) {
			return false
		}
		if t.tiles.Game.Serial != prevSerial || t.tiles.Game.Pending != prevPending {
			t.consecutiveTimeouts[p.seat-1] = 0
		}
		if t.tiles.Game.IsDone() {
			t.closing = true
			if t.wake != nil {
				select {
				case t.wake <- struct{}{}:
				default:
				}
			}
			return true
		}
		if t.tiles.Dirty {
			t.tiles.publish(t.peers, now)
		}
		return true
	}
	if t.id == 0 || t.closing || !t.pausedAt.IsZero() || le.Uint32(b[8:]) != 4 ||
		!t.deadline.IsZero() && !now.Before(t.deadline) {
		return true
	}
	i := p.seat - 1
	t.ready[i] = true
	// Only sample the turn shown by the referee. Once queued, a release
	// survives later previews and retries until the referee consumes it.
	if len(t.frame) == snapshotBytes && le.Uint32(t.frame[12:]) == uint32(i) &&
		le.Uint32(t.frame[28:]) == 4 && le.Uint32(t.frame[32:]) == le.Uint32(b[12:]) &&
		le.Uint32(t.frame[36:]) == le.Uint32(b[16:]) && le.Uint32(t.pending[i][40:]) != 1 {
		copy(t.pending[i][:], b)
	}
	return true
}

func (t *contest) forfeits(now time.Time, grace time.Duration) byte {
	var lost byte
	for i, since := range t.missingSince {
		if !since.IsZero() && t.missingUsed[i]+now.Sub(since) >= grace {
			lost |= 1 << i
		}
	}
	if !t.pausedAt.IsZero() {
		now = t.pausedAt
	}
	if t.deadline.IsZero() || now.Before(t.deadline) {
		return lost
	}
	if t.frame == nil {
		for i, ready := range t.ready {
			if !ready && t.peers[i] != nil {
				lost |= 1 << i
			}
		}
	} else if len(t.frame) == snapshotBytes && le.Uint32(t.frame[28:]) == 4 {
		// A release received before the deadline still gets its tick.
		i := le.Uint32(t.frame[12:])
		if i < seats && t.peers[i] != nil && le.Uint32(t.pending[i][40:]) != 1 {
			lost |= 1 << i
		}
	}
	return lost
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
	var frame []byte
	if t.tiles != nil {
		frame = t.tiles.Packet(i, !t.finished.IsZero(), time.Now())
	} else {
		frame = slices.Clone(t.frame)
		le.PutUint32(frame[roleOffset:], uint32(i+1))
	}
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

// A nil tick means the live game is paused. A false return aborts the
// game without settlement (no eligible player or a malformed snapshot).
type rankedTick struct {
	move  [moveBytes]byte
	frame []byte
	lost  byte
	skip  bool
}

func (l *league) nextTick(t *contest) (*rankedTick, bool) {
	l.mu.Lock()
	defer l.mu.Unlock()
	if t.frame != nil && (len(t.frame) != snapshotBytes || le.Uint32(t.frame[12:]) >= seats) {
		return nil, false
	}
	now := time.Now()
	if lost := t.forfeits(now, l.grace); lost != 0 {
		t.closing = true
		if lost == (1<<seats)-1 || t.peers == [seats]*player{} {
			return nil, false
		}
		// At expiry only the referee's completed rounds count.
		return &rankedTick{lost: lost, frame: slices.Clone(t.frame)}, true
	}
	if t.peers == [seats]*player{} {
		return nil, true
	}
	if t.frame == nil {
		for i, p := range t.peers {
			if p != nil && !t.ready[i] {
				return nil, true
			}
		}
		return &rankedTick{}, true
	}
	if le.Uint32(t.frame[28:]) != 4 {
		return &rankedTick{}, true // rolling and scoring never need input
	}
	i := le.Uint32(t.frame[12:])
	if !t.pausedAt.IsZero() {
		if now.Sub(t.pausedAt) < turnWait {
			return nil, true
		}
		return &rankedTick{skip: true}, true
	}
	if t.peers[i] == nil && le.Uint32(t.pending[i][40:]) != 1 {
		t.pausedAt = now
		t.notify(1)
		return nil, true
	}
	tick := &rankedTick{move: t.pending[i]}
	t.pending[i] = [moveBytes]byte{}
	return tick, true
}

// Start the aim clock once per turn, not on every preview or reconnect.
func (l *league) publish(t *contest, frame []byte) {
	l.mu.Lock()
	defer l.mu.Unlock()
	if !t.pausedAt.IsZero() {
		t.pausedAt = time.Time{}
		t.notify(0)
	}
	if le.Uint32(frame[28:]) != 4 {
		t.deadline = time.Time{}
		clear(t.pending[:])
	} else if t.frame == nil || le.Uint32(t.frame[28:]) != 4 || le.Uint32(t.frame[32:]) != le.Uint32(frame[32:]) {
		t.deadline = time.Now().Add(min(l.grace, crestTurnGrace))
		clear(t.pending[:])
	}
	t.frame = frame
	for i := range t.peers {
		t.sendFrame(i)
	}
}

func (l *league) run(t *contest) {
	defer l.running.Done()
	limit := 30 * time.Minute
	if isRiichi(t.layout) {
		limit = 3 * time.Hour
	}
	ctx, cancel := context.WithTimeout(l.ctx, limit)
	var id uint64
	var final *rankedTick
	var referee *referee
	var err error
	defer func() {
		l.mu.Lock()
		t.closing = true
		l.mu.Unlock()
		cancel()
		if referee != nil {
			referee.close()
		}
		l.finish(t, id, final)
	}()
	l.mu.Lock()
	if t.wake == nil {
		t.wake = make(chan struct{}, 1)
	}
	dropped := ctx.Err() != nil || slices.Contains(t.peers[:], nil)
	l.mu.Unlock()
	if dropped {
		return
	}
	if !isRiichi(t.layout) {
		referee, err = startReferee(ctx, l.worker, t.layout)
		if err != nil {
			return
		}
		l.mu.Lock()
		dropped = ctx.Err() != nil || slices.Contains(t.peers[:], nil)
		l.mu.Unlock()
		if dropped {
			return
		}
	}
	id, err = l.book.allocate()
	if err != nil || l.accounts.authorize(ctx, id, t.layout, t.ids, t.offers) != nil {
		return
	}
	l.mu.Lock()
	if ctx.Err() != nil || slices.Contains(t.peers[:], nil) {
		l.mu.Unlock()
		return
	}
	t.id = id
	if isRiichi(t.layout) {
		t.tiles = dealTiles(t.layout, time.Now())
	} else {
		t.deadline = time.Now().Add(l.grace)
	}
	for i := range t.peers {
		t.welcome(i)
	}
	if t.tiles != nil {
		t.tiles.publish(t.peers, time.Now())
	}
	l.mu.Unlock()
	ticker := time.NewTicker(l.tick)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			if isRiichi(t.layout) {
				l.mu.Lock()
				if t.tiles != nil && t.tiles.Game.IsDone() {
					final = &rankedTick{}
					t.closing = true
				}
				l.mu.Unlock()
			}
			return
		case <-t.wake:
		case <-ticker.C:
		}
		if isRiichi(t.layout) {
			l.mu.Lock()
			now := time.Now()
			lost := t.forfeits(now, l.grace)
			empty := t.peers == [seats]*player{}
			if !empty && lost == 0 && !t.tiles.Game.IsDone() {
				if timedOut := t.tiles.advance(t.peers, t.missingSince, now); timedOut != 0 {
					lost |= t.recordTurnTimeouts(timedOut)
				}
			}
			if t.tiles.Game.IsDone() || lost != 0 {
				if t.tiles.Game.IsDone() {
					lost = 0
				}
				if t.tiles.Game.IsDone() || (!empty && lost != (1<<seats)-1) {
					final = &rankedTick{lost: lost}
				}
				t.closing = true
				l.mu.Unlock()
				return
			}
			t.tiles.publish(t.peers, now)
			l.mu.Unlock()
			continue
		}
		tick, ok := l.nextTick(t)
		if !ok {
			return
		}
		if tick == nil {
			continue
		}
		if tick.frame == nil {
			// Also gives a valid zero-score board for a timeout on entry.
			tick.frame, err = referee.tick(tick.move, tick.skip)
			if err != nil {
				return
			}
		}
		if tick.lost != 0 {
			le.PutUint32(tick.frame[28:], 7)
			clear(tick.frame[40:64])                 // gesture
			clear(tick.frame[116:132])               // phase time, impact and drop
			clear(tick.frame[snapshotBytes-8*36-4:]) // contacts
		}
		if le.Uint32(tick.frame[28:]) == 7 {
			final = tick
			return
		}
		l.publish(t, tick.frame)
	}
}

func (l *league) finish(t *contest, id uint64, final *rankedTick) {
	// The table stays reserved but closed through the durable transaction.
	var entry receipt
	var published bool
	if final != nil {
		r := result{Players: t.ids}
		var err error
		if t.tiles != nil {
			entry, published, err = l.book.settleEastPublished(id, t.ids, t.tiles.Completed, final.lost)
		} else {
			for i := range r.Scores {
				r.Scores[i] = le.Uint32(final.frame[64+4*i:])
			}
			entry, published, err = l.book.settlePublished(id, r, final.lost)
		}
		if err != nil {
			if published {
				log.Printf("ranked settlement published for match %d with uncertain directory sync: %v", id, err)
			}
			final = nil
		}
	}
	if final == nil && id != 0 && !published {
		if err := l.book.cancel(id); err != nil {
			log.Print("ranked refund pending, reload durable state before reopening")
		}
	}
	l.mu.Lock()
	defer l.mu.Unlock()
	l.active = nil
	switch {
	case final != nil:
		t.frame, t.receipt, t.finished = final.frame, entry, time.Now()
		clear(t.missingSince[:])
		t.pausedAt, t.deadline = time.Time{}, time.Time{}
		clear(t.pending[:])
		l.results[id] = t
		t.expiry = time.AfterFunc(l.grace, func() {
			l.mu.Lock()
			defer l.mu.Unlock()
			l.forget(t)
		})
		for i := range t.peers {
			t.sendFrame(i)
		}
	case t.id == 0 && slices.Contains(t.peers[:], nil) && l.ctx.Err() == nil:
		// An entrant left before seating. Keep the other sockets and their
		// original queue ages, even if new players joined during admission.
		line := l.line
		for _, p := range t.peers {
			if p != nil {
				p.seat = 0
				line = append(line, p)
			}
		}
		slices.SortStableFunc(line, func(a, b *player) int { return a.queued.Compare(b.queued) })
		l.line = line
	default:
		for _, p := range t.peers {
			if p != nil {
				p.control([]byte{'D'})
				close(p.out)
			}
		}
	}
	l.match()
}

// Called under mu by the receipt timer or shutdown, whichever comes first.
func (l *league) forget(t *contest) {
	if l.results[t.id] != t {
		return
	}
	delete(l.results, t.id)
	for _, p := range t.peers {
		if p != nil {
			close(p.out)
		}
	}
}
