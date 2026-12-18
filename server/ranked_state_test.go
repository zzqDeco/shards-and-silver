package main

import (
	"context"
	"os"
	"strconv"
	"testing"
	"time"
)

func rankedPeer(id string, offer uint64) *player {
	return &player{account: id, offer: offer, detailed: true, out: make(chan []byte, 32)}
}

func aimingTable() (*league, *contest) {
	l := newLeague(context.Background(), nil, nil, "")
	c := &contest{id: 1, frame: make([]byte, snapshotBytes), deadline: time.Now().Add(l.grace)}
	c.frame[0], c.frame[28] = seats, 4
	for i := range c.peers {
		c.ids[i] = strconv.Itoa(i)
		c.peers[i] = rankedPeer(c.ids[i], 51)
		c.peers[i].seat = i + 1
		c.ready[i] = true
	}
	l.active = c
	return l, c
}

func TestRankedReleaseAndDeadline(t *testing.T) {
	l, c := aimingTable()
	var shot [moveBytes]byte
	shot[0], shot[8], shot[40] = 1, 4, 1
	preview := shot
	preview[40] = 0
	if !l.move(c.peers[0], shot[:]) || !l.move(c.peers[0], preview[:]) {
		t.Fatal("valid action rejected")
	}
	c.deadline = time.Now().Add(-time.Millisecond)
	tick, ok := l.nextTick(c)
	if !ok || tick == nil || tick.move != shot || tick.lost != 0 {
		t.Fatal("a preview or the next clock tick erased an on-time release")
	}
	// An invalid release leaves the referee in the same aim. Neither a new
	// frame nor another release after the deadline buys a second turn.
	l.publish(c, c.frame)
	l.move(c.peers[0], shot[:])
	if tick, ok = l.nextTick(c); !ok || tick == nil || tick.lost != 1 {
		t.Fatal("idle aiming seat avoided its deadline")
	}
}

func TestRankedSpectatorDropAndIndependentBudget(t *testing.T) {
	l, c := aimingTable()
	var shot [moveBytes]byte
	shot[0], shot[8], shot[40] = 1, 4, 1
	l.move(c.peers[0], shot[:])
	l.leave(c.peers[1])
	if tick, ok := l.nextTick(c); !ok || tick == nil || tick.move != shot || len(c.peers[0].out) != 0 {
		t.Fatal("observer loss erased a release or paused the aiming seat")
	}
	c.missingSince[1] = time.Now().Add(-110 * time.Second)
	old := c.deadline
	back := rankedPeer(c.ids[1], 51)
	if joined, retry := l.resume(back, 0, c.id); !joined || retry || c.deadline != old {
		t.Fatal("observer rejoin changed the active turn clock")
	}
	if tick, ok := l.nextTick(c); !ok || tick == nil || tick.move != [moveBytes]byte{} {
		t.Fatal("resume fired a discarded shot")
	}
	l.leave(back)
	l.leave(c.peers[2])
	c.missingSince[1] = time.Now().Add(-11 * time.Second)
	if tick, ok := l.nextTick(c); !ok || tick == nil || tick.lost != 1<<1 {
		t.Fatal("rejoin reset the first seat's budget or penalized the recent dropout")
	}
}

func TestRankedWaitBelongsToAimingSeat(t *testing.T) {
	l, c := aimingTable()
	l.leave(c.peers[1])
	c.missingSince[1] = time.Now().Add(-40 * time.Second)
	if tick, ok := l.nextTick(c); !ok || tick == nil || tick.skip {
		t.Fatal("missing spectator held up turn one")
	}
	c.frame[12] = 1
	if tick, ok := l.nextTick(c); !ok || tick != nil || c.pausedAt.IsZero() {
		t.Fatal("did not start a fresh five-second wait on turn two")
	}
	if b := rankedPacket(t, c.peers[0], 'P'); b[1] != 1 {
		t.Fatal("no turn wait notice")
	}
	l.leave(c.peers[2])
	c.pausedAt = time.Now().Add(-4 * time.Second)
	if tick, ok := l.nextTick(c); !ok || tick != nil {
		t.Fatal("skipped early")
	}
	if joined, _ := l.resume(rankedPeer(c.ids[1], 51), 0, c.id); !joined || !c.pausedAt.IsZero() {
		t.Fatal("other missing seat prevented the owner from resuming")
	}
	if b := rankedPacket(t, c.peers[0], 'P'); b[1] != 0 {
		t.Fatal("missing resume notice")
	}
	if tick, ok := l.nextTick(c); !ok || tick == nil || tick.skip {
		t.Fatal("skipped a player who returned in time")
	}
	l.leave(c.peers[1])
	l.nextTick(c)
	c.pausedAt = time.Now().Add(-5 * time.Second)
	if joined, _ := l.resume(rankedPeer(c.ids[1], 51), 0, c.id); !joined {
		t.Fatal("missed turn must not end the seat's reconnect window")
	}
	if tick, ok := l.nextTick(c); !ok || tick == nil || !tick.skip || tick.lost != 0 {
		t.Fatal("a late rejoin reclaimed an expired turn")
	}
}

func TestRankedReadyAndCommittedReleaseSurviveLoss(t *testing.T) {
	l, c := aimingTable()
	frame := c.frame
	c.frame = nil
	c.ready[1] = false
	l.leave(c.peers[1])
	if tick, ok := l.nextTick(c); !ok || tick == nil {
		t.Fatal("the connected seats were ready")
	}
	l.publish(c, frame)
	var shot [moveBytes]byte
	shot[0], shot[8], shot[40] = 1, 4, 1
	l.move(c.peers[0], shot[:])
	l.leave(c.peers[0])
	if tick, ok := l.nextTick(c); !ok || tick == nil || tick.move != shot || tick.skip {
		t.Fatal("launch committed before the shooter disconnected was lost")
	}
}

func TestRankedInvalidFrameDoesNotLockLeague(t *testing.T) {
	l, c := aimingTable()
	for _, index := range []uint32{seats, ^uint32(0)} {
		le.PutUint32(c.frame[12:], index)
		if _, ok := l.nextTick(c); ok {
			t.Fatal("out-of-range turn accepted")
		}
	}
	c.frame = c.frame[:8]
	if _, ok := l.nextTick(c); ok {
		t.Fatal("truncated snapshot accepted")
	}
	l.leave(c.peers[0]) // still able to take the league lock
}

func rankedPacket(t *testing.T, p *player, kind byte) []byte {
	t.Helper()
	timeout := time.After(4 * time.Second)
	for {
		select {
		case b, ok := <-p.out:
			if !ok {
				t.Fatalf("socket closed before %c", kind)
			}
			if b[0] == kind {
				return b
			}
			if kind == 'S' && b[0] == 'W' || kind == 'T' && len(b) == snapshotBytes {
				continue
			}
			t.Fatalf("got %d before %c", b[0], kind)
		case <-timeout:
			t.Fatalf("no %c packet", kind)
		}
	}
}

type delayedAdmission struct {
	accounts
	held, proceed chan struct{}
}

func (a *delayedAdmission) authorize(ctx context.Context, id uint64, layout byte, ids [seats]string, offers [seats]uint64) error {
	if err := a.accounts.authorize(ctx, id, layout, ids, offers); err != nil || id != 1 {
		return err
	}
	close(a.held)
	select {
	case <-a.proceed:
		return nil
	case <-ctx.Done():
		return ctx.Err()
	}
}

func TestRankedDepartureBeforeSeatingAndShutdown(t *testing.T) {
	worker := os.Getenv("SHARDS_REFEREE")
	if worker == "" {
		t.Skip("set SHARDS_REFEREE")
	}
	a := testHouse(t, demoRules)
	ids, offers := group(t, a)
	gate := &delayedAdmission{a, make(chan struct{}), make(chan struct{})}
	ctx, cancel := context.WithCancel(context.Background())
	l := newLeague(ctx, gate, a.book, worker)
	l.pick = func() byte { return 0 }
	defer func() { cancel(); l.wait() }()
	var players [seats]*player
	for i, id := range ids {
		players[i] = rankedPeer(id, offers[i])
		if !l.queue(players[i]) {
			t.Fatal("queue rejected")
		}
	}
	select {
	case <-gate.held:
	case <-time.After(4 * time.Second):
		t.Fatal("admission never started")
	}
	l.leave(players[3])
	close(gate.proceed)
	l.running.Wait()
	balances(t, a.book, ids, [seats]int64{10, 10, 10, 10})
	if l.active != nil || len(l.line) != seats-1 {
		t.Fatal("remaining players were not requeued")
	}
	for i, p := range l.line {
		if p != players[i] || p.seat != 0 {
			t.Fatal("surviving queue order changed")
		}
	}
	players[3] = rankedPeer(ids[3], offers[3])
	if !l.queue(players[3]) {
		t.Fatal("replacement rejected")
	}
	for i, p := range players {
		if msg := rankedPacket(t, p, 'S'); msg[1] != byte(i+1) || le.Uint64(msg[2:]) != 2 {
			t.Fatal("incorrect seat after requeue")
		}
	}
	balances(t, a.book, ids, [seats]int64{5, 5, 5, 5})
	cancel()
	l.wait()
	balances(t, a.book, ids, [seats]int64{10, 10, 10, 10})
	if len(a.book.Receipts) != 0 || a.book.Ledger.Admissions[1].Status != "refunded" || a.book.Ledger.Admissions[2].Status != "refunded" {
		t.Fatal("shutdown returned before both refunds")
	}
}

func TestRankedTimeoutCommitAndReplay(t *testing.T) {
	s := withWorker(t)
	l := s.l
	var players [seats]*player
	queue := func(ids [seats]string) {
		t.Helper()
		for i := range players {
			players[i] = rankedPeer(ids[i], 51)
			if !l.queue(players[i]) {
				t.Fatal("queue rejected")
			}
		}
		for _, p := range players {
			rankedPacket(t, p, 'S')
		}
	}
	queue([seats]string{"0", "1", "2", "3"})
	for i, p := range players[:3] {
		var ready [moveBytes]byte
		ready[0], ready[8] = byte(i+1), 4
		l.move(p, ready[:])
	}
	// Freeze settlement at the storage boundary. The other seats must
	// neither restart the game nor broadcast pause notices in this state.
	func() {
		l.book.mu.Lock()
		defer l.book.mu.Unlock()
		l.mu.Lock()
		l.active.deadline = time.Now().Add(-time.Second)
		l.mu.Unlock()
		until := time.Now().Add(4 * time.Second)
		for {
			l.mu.Lock()
			closing := l.active.closing
			l.mu.Unlock()
			if closing {
				break
			}
			if time.Now().After(until) {
				t.Fatal("missing ready timeout")
			}
			time.Sleep(time.Millisecond)
		}
		l.leave(players[0])
		if l.seatFor("0") != nil {
			t.Fatal("stale live seat advertised while committing")
		}
		if joined, retry := l.resume(rankedPeer("0", 51), 0, 1); joined || !retry {
			t.Fatal("commit must be retried")
		}
	}()
	for _, p := range players[1:] {
		if msg := rankedPacket(t, p, 'T'); msg[13] != 1<<3 {
			t.Fatal("wrong readiness forfeits")
		}
		if frame := rankedPacket(t, p, seats); frame[28] != 7 {
			t.Fatal("missing final board")
		}
	}
	if l.seatFor("0") != nil || !l.admitted("0") || l.admitted("3") {
		t.Fatal("invalid replay eligibility")
	}
	if joined, retry := l.resume(rankedPeer("3", 51), 0, 1); joined || retry {
		t.Fatal("forfeiter reclaimed the old seat")
	}
	old := players[1]
	queue([seats]string{"0", "1", "2", "4"}) // no wait for the previous result window
	back := rankedPeer("0", 51)
	if joined, retry := l.resume(back, 0, 1); !joined || retry {
		t.Fatal("winner could not retrieve a receipt during the next match")
	}
	rankedPacket(t, back, 'S')
	if msg := rankedPacket(t, back, 'T'); msg[13] != 1<<3 || le.Uint32(msg[9:]) != 1 {
		t.Fatal("different replayed receipt")
	}
	if frame := rankedPacket(t, back, seats); frame[roleOffset] != 1 || frame[28] != 7 {
		t.Fatal("wrong replayed frame")
	}
	l.leave(back)
	l.leave(old)
	if seat := l.seatFor("0"); seat == nil || seat.Match != 2 || len(players[0].out) != 0 {
		t.Fatal("receipt socket affected new table")
	}
}
