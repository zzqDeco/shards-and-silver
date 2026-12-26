package main

import (
	"bytes"
	"context"
	"errors"
	"log"
	"math/bits"
	"os"
	"strconv"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"shards-and-silver/relay/riichi"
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

func TestCrestTurnGraceCappedAt45s(t *testing.T) {
	l, c := aimingTable()
	c.frame = nil
	frame := make([]byte, snapshotBytes)
	frame[0], frame[28] = seats, 4
	l.publish(c, frame)
	rem := time.Until(c.deadline)
	if rem < 40*time.Second || rem > crestTurnGrace+time.Second {
		t.Fatalf("default Crest turn deadline = %v, want ~%v", rem, crestTurnGrace)
	}
	l.grace = 100 * time.Millisecond
	next := make([]byte, snapshotBytes)
	next[0], next[28], next[32] = seats, 4, 1
	l.publish(c, next)
	rem = time.Until(c.deadline)
	if rem <= 0 || rem > 250*time.Millisecond {
		t.Fatalf("short test grace override not respected: %v", rem)
	}
}

type countingAccounts struct {
	accounts
	authCalls atomic.Int32
}

func (c *countingAccounts) authorize(ctx context.Context, id uint64, layout byte, ids [seats]string, offers [seats]uint64) error {
	c.authCalls.Add(1)
	return c.accounts.authorize(ctx, id, layout, ids, offers)
}

func TestPreSeatingDropSkipsAllocateAndAuthorize(t *testing.T) {
	for _, layout := range []byte{0, 2} {
		a := testHouse(t, demoRules)
		ids, offers := group(t, a)
		counted := &countingAccounts{accounts: a}
		l := newLeague(context.Background(), counted, a.book, "/nonexistent-referee")
		c := &contest{layout: layout, ids: ids, offers: offers, wake: make(chan struct{}, 1)}
		for i := range seats - 1 {
			c.peers[i] = rankedPeer(ids[i], offers[i])
			c.peers[i].seat = i + 1
		}
		// Seat 3 dropped before l.run starts.
		l.active = c
		l.running.Add(1)
		l.run(c)
		if a.book.Next != 0 || counted.authCalls.Load() != 0 {
			t.Fatalf("layout %d: pre-seating drop still allocated (%d) or authorized (%d)", layout, a.book.Next, counted.authCalls.Load())
		}
		if l.active != nil || len(l.line) != seats-1 {
			t.Fatalf("layout %d: surviving peers not requeued (len=%d)", layout, len(l.line))
		}
	}
}

func TestFinishPublishedSyncErrorDoesNotCancelOrLogRefundPending(t *testing.T) {
	for _, tc := range []struct {
		name   string
		layout byte
	}{
		{"crest", 0},
		{"riichi", 2},
	} {
		t.Run(tc.name, func(t *testing.T) {
			a := testHouse(t, demoRules)
			ids, offers := group(t, a)
			id, err := a.book.allocate()
			if err != nil || a.authorize(context.Background(), id, tc.layout, ids, offers) != nil {
				t.Fatal("setup admission failed")
			}
			l := newLeague(context.Background(), a, a.book, "")
			c := &contest{id: id, layout: tc.layout, ids: ids, offers: offers}
			for i := range seats {
				c.peers[i] = rankedPeer(ids[i], offers[i])
			}
			var final *rankedTick
			if isRiichi(tc.layout) {
				c.tiles = dealTiles(tc.layout, time.Now())
				final = &rankedTick{}
			} else {
				frame := make([]byte, snapshotBytes)
				frame[0], frame[28] = seats, 7
				le.PutUint32(frame[64:], 9)
				le.PutUint32(frame[68:], 6)
				le.PutUint32(frame[72:], 3)
				final = &rankedTick{frame: frame}
			}
			l.active = c
			a.book.syncDir = func(*os.File) error { return errors.New("simulated syncDir failure") }

			var logBuf bytes.Buffer
			prevOut := log.Writer()
			log.SetOutput(&logBuf)
			l.finish(c, id, final)
			log.SetOutput(prevOut)

			if strings.Contains(logBuf.String(), "ranked refund pending") {
				t.Fatalf("falsely logged refund pending after published settlement: %s", logBuf.String())
			}
			if !a.book.failedAtomic.Load() {
				t.Fatal("failedAtomic not latched")
			}
			disk, err := loadStandings(a.book.path)
			if err != nil {
				t.Fatal(err)
			}
			if _, ok := disk.Receipts[id]; !ok || disk.Ledger.Admissions[id].Status != "distributed" {
				t.Fatal("published settlement missing or wrongly refunded on disk")
			}
		})
	}
}

func advanceGameToFinalDiscard(t *testing.T, g *riichi.Game) (actor int, discard byte) {
	t.Helper()
	for step := range 10000 {
		if g.IsDone() {
			t.Fatal("game finished before reaching final discard")
		}
		if g.Hand == 3 && g.Remaining == 0 && g.Phase == 'd' && !riichi.Tenpai(g.Hands[g.Dealer], g.Melds[g.Dealer]) {
			for _, a := range g.Actions(g.Actor) {
				if a.Kind == 'd' {
					return g.Actor, a.Tile
				}
			}
		}
		seat := bits.TrailingZeros8(g.Pending)
		if err := g.Timeout(seat); err != nil {
			t.Fatalf("step %d timeout failed: %v", step, err)
		}
	}
	t.Fatal("did not reach East 4 final discard")
	return 0, 0
}

func TestRankedRiichiPostWinCtxDoneSettlesInsteadOfRefund(t *testing.T) {
	a := testHouse(t, demoRules)
	ids, offers := group(t, a)
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	l := newLeague(ctx, a, a.book, "")
	l.pick = func() byte { return 2 }
	l.tick = 10 * time.Second // ticker must not be needed after final move

	var players [seats]*player
	for i, id := range ids {
		players[i] = rankedPeer(id, offers[i])
		if !l.queue(players[i]) {
			t.Fatal("queue rejected")
		}
	}
	for _, p := range players {
		rankedPacket(t, p, 'S')
	}

	l.mu.Lock()
	c := l.active
	actor, tile := advanceGameToFinalDiscard(t, c.tiles.Game)
	for i, s := range c.tiles.Game.Scores {
		c.tiles.Completed[i] = int32(s)
	}
	cmd := make([]byte, moveBytes)
	cmd[0], cmd[4], cmd[8], cmd[16], cmd[17] = byte(actor+1), 2, 'J', 'd', tile
	le.PutUint32(cmd[12:], c.tiles.Game.Serial)
	l.mu.Unlock()

	if !l.move(players[actor], cmd) {
		t.Fatal("final move rejected")
	}
	// Immediately cancel match context before the 10s ticker can fire.
	cancel()
	l.wait()

	a.book.mu.Lock()
	defer a.book.mu.Unlock()
	if len(a.book.Receipts) != 1 || a.book.Ledger.Admissions[1].Status != "distributed" {
		t.Fatalf("post-win ctx.Done refunded instead of settling: receipts=%d status=%s",
			len(a.book.Receipts), a.book.Ledger.Admissions[1].Status)
	}
}

func TestRankedRiichiAFKTurnTimeoutForfeit(t *testing.T) {
	// Unit-check consecutive (3) and cumulative (6) thresholds plus voluntary reset.
	c := &contest{}
	if c.recordTurnTimeouts(1<<1) != 0 || c.recordTurnTimeouts(1<<1) != 0 {
		t.Fatal("forfeited before 3 consecutive timeouts")
	}
	if c.recordTurnTimeouts(1<<1) != 1<<1 {
		t.Fatal("did not forfeit on 3rd consecutive timeout")
	}
	c2 := &contest{}
	for range 2 {
		if c2.recordTurnTimeouts(1<<2) != 0 || c2.recordTurnTimeouts(1<<2) != 0 {
			t.Fatal("forfeited early")
		}
		c2.consecutiveTimeouts[2] = 0 // voluntary move resets consecutive count
	}
	if c2.recordTurnTimeouts(1<<2) != 0 {
		t.Fatal("forfeited at 5 total timeouts")
	}
	if c2.recordTurnTimeouts(1<<2) != 1<<2 {
		t.Fatal("did not forfeit at 6 cumulative timeouts")
	}

	// End-to-end through l.run: stale wrong-serial moves must not reset consecutive
	// timeouts, and hitting the limit forfeits the AFK seat.
	a := testHouse(t, demoRules)
	ids, offers := group(t, a)
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	l := newLeague(ctx, a, a.book, "")
	l.pick = func() byte { return 2 }
	l.tick = 5 * time.Millisecond
	defer func() { cancel(); l.wait() }()

	var players [seats]*player
	for i, id := range ids {
		players[i] = rankedPeer(id, offers[i])
		if !l.queue(players[i]) {
			t.Fatal("queue rejected")
		}
	}
	for _, p := range players {
		rankedPacket(t, p, 'S')
	}

	l.mu.Lock()
	active := l.active
	expired := dealTiles(2, time.Now().Add(-21*time.Second))
	afk := expired.Game.Actor
	active.tiles = expired
	active.consecutiveTimeouts[afk] = maxConsecutiveTurnTimeouts - 1
	// A stale move with wrong serial must not reset consecutiveTimeouts.
	stale := make([]byte, moveBytes)
	stale[0], stale[4], stale[8], stale[16], stale[17] = byte(afk+1), 2, 'J', 'd', expired.Game.Draw
	le.PutUint32(stale[12:], expired.Game.Serial+99)
	l.mu.Unlock()

	if !l.move(players[afk], stale) {
		t.Fatal("stale move should be ignored cleanly")
	}
	// Wait for settlement receipt on a non-AFK seat.
	other := (afk + 1) % seats
	timeout := time.After(3 * time.Second)
	for {
		select {
		case msg, ok := <-players[other].out:
			if !ok {
				t.Fatal("socket closed before AFK forfeit receipt")
			}
			if msg[0] == 'T' {
				if msg[13] != 1<<afk {
					t.Fatalf("forfeit mask = %04b, want %04b", msg[13], 1<<afk)
				}
				return
			}
		case <-timeout:
			t.Fatal("timed out waiting for AFK forfeit settlement")
		}
	}
}
