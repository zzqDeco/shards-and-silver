package riichi

import (
	"testing"
	"time"
)

func TestSeatFramesAndFinalReceipt(t *testing.T) {
	now := time.Now()
	for _, key := range []byte{2, 3} {
		table := Deal(key, now)
		g := table.Game
		for i := range 4 {
			b := table.Packet(i, false, now)
			if len(b) != 512 || b[20] != byte(i+1) || b[3] != key {
				t.Fatal("wrong private seat")
			}
			var rack [34]byte
			for _, v := range b[84:98] {
				if v != 255 {
					rack[v]++
				}
			}
			for id, count := range g.Hands[i] {
				if int(rack[id]) != int(count) {
					t.Fatal("another rack was sent")
				}
			}
			if i != g.Actor && (b[16] != 255 || b[288] != 0) {
				t.Fatal("opponent received a private draw or option")
			}
		}
		// East 4. The fourth seat can win on the first seat's six.
		g = position()
		g.Hands[3] = scoreTiles(whiteWait)
		throwSix(t, g, 'd')
		table.Game = g
		cmd := make([]byte, MoveBytes)
		cmd[0], cmd[4], cmd[8], cmd[16], cmd[17] = 4, key, 'J', 'w', 5
		le.PutUint32(cmd[12:], g.Serial)
		if table.Move(0, cmd, now) || g.IsDone() {
			t.Fatal("forged seat")
		}
		if !table.Move(3, cmd, now) || !g.IsDone() || table.Completed[3] <= 25000 || table.Completed[0] >= 25000 {
			t.Fatal("winning action did not settle")
		}
		scores := table.Completed
		if !table.Move(3, cmd, now) || scores != table.Completed {
			t.Fatal("duplicate changed settlement")
		}
		for i := range 4 {
			b := table.Packet(i, true, now)
			if b[8] != 'e' || b[22] != 8 || b[288] != 0 {
				t.Fatal("wrong winners or legal actions after finish")
			}
			for j, want := range scores {
				if int32(le.Uint32(b[32+j*4:])) != want {
					t.Fatal("seat scores diverged")
				}
			}
		}
	}
}

func TestPacketYakumanClampsAndCutoffSanitization(t *testing.T) {
	now := time.Now()
	table := Deal(2, now)
	g := position()
	g.Honba = 300
	g.Sticks = 260
	g.Hands[3] = scoreTiles("9m19p19s11234567z")
	g.Hands[0] = scoreTiles(tenpaiHand)
	g.Hands[0][0]++
	g.turn(0, 0, false, 0)
	play(t, g, 0, 'd', 0)
	play(t, g, 3, 'w', 0)
	table.Game = g
	for i, s := range g.Scores {
		table.Completed[i] = int32(s)
	}
	b := table.Packet(3, true, now)
	if b[12] != 255 || b[13] != 0 { // Sticks cleared to 0 on win; Honba clamped
		t.Fatalf("unexpected clamps on win: honba=%d sticks=%d", b[12], b[13])
	}
	if b[26] != 0 {
		t.Fatalf("reserved byte b[26] modified: %d", b[26])
	}
	if b[28+3] != 1 || b[28+0] != 0 {
		t.Fatalf("yakuman counts wrong: %v", b[28:32])
	}

	// Disconnect cutoff during an active Phase 'd' turn must hide g.Draw (b[16]=255),
	// clamp Honba/Sticks, leave b[26]=0, and zero LastResult's Yakuman/Han/Fu/Delta.
	cut := Deal(3, now)
	cut.Game.Honba = 300
	cut.Game.Sticks = 290
	cut.Game.LastResult = ResultInfo{
		Kind:    't',
		Winners: 1,
		Delta:   [4]int{6000, -2000, -2000, -2000},
		Results: [4]Result{0: {Han: 13, Fu: 40, Yakuman: 2}},
	}
	cut.Completed = [4]int32{24000, 25000, 25000, 25000}
	actor := cut.Game.Actor
	pkt := cut.Packet(actor, true, now)
	if pkt[8] != 'e' || pkt[12] != 255 || pkt[13] != 255 || pkt[16] != NoTile || pkt[21] != 0 || pkt[22] != 0 || pkt[26] != 0 {
		t.Fatalf("cutoff header leaked state: phase=%c honba=%d sticks=%d draw=%d res=%d win=%d b26=%d",
			pkt[8], pkt[12], pkt[13], pkt[16], pkt[21], pkt[22], pkt[26])
	}
	for seat := range 4 {
		if pkt[28+seat] != 0 || pkt[76+seat] != 0 || pkt[80+seat] != 0 || le.Uint32(pkt[48+4*seat:]) != 0 {
			t.Fatalf("cutoff leaked previous hand result for seat %d", seat)
		}
	}
}

func TestPartialPhaseRDirtySeatsNoTimingLeak(t *testing.T) {
	t0 := time.Now()
	table := Deal(2, t0)
	if mask := table.DueMask(t0); mask != 0x0f {
		t.Fatalf("initial DueMask = %04b, want 1111", mask)
	}
	g := position()
	g.Hands[1] = scoreTiles(chiHand)
	g.Hands[2] = scoreTiles(ponHand)
	throwSix(t, g, 'd')
	table.Game = g
	table.readyAt = t0
	table.deadline = t0.Add(6 * time.Second)
	table.Dirty, table.DirtySeats = false, 0

	// Seat 1 sends a partial reply while Seat 2 is still thinking.
	cmd := make([]byte, MoveBytes)
	cmd[0], cmd[4], cmd[8], cmd[16], cmd[17] = 2, 2, 'J', 'x', NoTile
	le.PutUint32(cmd[12:], g.Serial)
	t1 := t0.Add(200 * time.Millisecond)
	if !table.Move(1, cmd, t1) {
		t.Fatal("partial pass rejected")
	}
	if table.DirtySeats != 1<<1 {
		t.Fatalf("DirtySeats = %04b, want 0010", table.DirtySeats)
	}
	if mask := table.DueMask(t1); mask != 1<<1 {
		t.Fatalf("DueMask after partial reply = %04b, want 0010", mask)
	}
	// Regular 1 Hz refresh at t0+1s must NOT have been delayed to t1+1s.
	if mask := table.DueMask(t0.Add(999 * time.Millisecond)); mask != 0 {
		t.Fatalf("unexpected early refresh: %04b", mask)
	}
	if mask := table.DueMask(t0.Add(time.Second)); mask != 0x0f {
		t.Fatalf("1 Hz refresh delayed after partial reply: %04b", mask)
	}
	// Seat 2 finishes Phase 'r' -> serial advances, all 4 seats dirty.
	cmd2 := make([]byte, MoveBytes)
	cmd2[0], cmd2[4], cmd2[8], cmd2[16], cmd2[17] = 3, 2, 'J', 'p', 5
	le.PutUint32(cmd2[12:], g.Serial)
	t2 := t0.Add(1200 * time.Millisecond)
	if !table.Move(2, cmd2, t2) {
		t.Fatal("pon rejected")
	}
	if mask := table.DueMask(t2); mask != 0x0f {
		t.Fatalf("DueMask after Phase 'r' resolve = %04b, want 1111", mask)
	}
}

func TestAdvanceReturnsConnectedTurnTimeoutMask(t *testing.T) {
	t0 := time.Now()
	table := Deal(2, t0)
	actor := table.Game.Actor
	// Connected Phase 'd' timeout -> returns 1 << actor.
	if got := table.Advance(t0.Add(20*time.Second), 0, [4]time.Time{}, 5*time.Second); got != 1<<actor {
		t.Fatalf("connected turn timeout = %04b, want %04b", got, 1<<actor)
	}
	// Absent Phase 'd' timeout -> returns 0 (handled by disconnect grace).
	table2 := Deal(2, t0)
	actor2 := table2.Game.Actor
	var missing [4]time.Time
	missing[actor2] = t0
	if got := table2.Advance(t0.Add(5*time.Second), 1<<actor2, missing, 5*time.Second); got != 0 {
		t.Fatalf("absent turn timeout = %04b, want 0", got)
	}
	// Connected Phase 'r' reaction timeout -> returns 0 (passing a call is not a turn timeout).
	table3 := Deal(2, t0)
	g := position()
	g.Hands[2] = scoreTiles(ponHand)
	throwSix(t, g, 'd')
	table3.Game = g
	table3.readyAt = t0
	table3.deadline = t0.Add(6 * time.Second)
	if got := table3.Advance(t0.Add(6*time.Second), 0, [4]time.Time{}, 5*time.Second); got != 0 {
		t.Fatalf("phase r timeout = %04b, want 0", got)
	}
}

func TestReactionDeadline(t *testing.T) {
	start := time.Unix(100, 0)
	offer := func() *Table {
		table := Deal(2, start)
		table.Game = position()
		g := table.Game
		g.Hands[1], g.Hands[2] = scoreTiles(chiHand), scoreTiles(ponHand)
		serial := g.Serial
		throwSix(t, g, 'd')
		table.changed(0, serial, 0, start)
		if g.Pending != 6 || table.Packet(2, false, start)[26] != 10 {
			t.Fatal("expected a ten-second response for chi and pon")
		}
		return table
	}
	reply := func(table *Table, seat int, after time.Duration, kind, tile byte) {
		cmd := make([]byte, MoveBytes)
		cmd[0], cmd[4], cmd[8], cmd[16], cmd[17] = byte(seat+1), 2, 'J', kind, tile
		le.PutUint32(cmd[12:], table.Game.Serial)
		if !table.Move(seat, cmd, start.Add(after)) {
			t.Fatal("invalid reply")
		}
	}
	table := offer()
	reply(table, 1, time.Second, 'c', 3)
	nine := start.Add(9 * time.Second)
	b := table.Packet(2, false, nine)
	if le.Uint16(b[18:]) != 10 || b[26] != 10 || b[288] == 0 {
		t.Fatal("partial response must not restart or shorten the clock")
	}
	reply(table, 2, 9*time.Second, 'p', 5)
	if table.Game.Actor != 2 || table.Game.Phase != 'd' || table.deadline != nine.Add(20*time.Second) {
		t.Fatal("late pon should immediately win priority and start a full turn")
	}
	table = offer()
	reply(table, 1, time.Second, 'c', 3)
	reply(table, 2, 10*time.Second, 'p', 5)
	table.Advance(start.Add(10*time.Second), 0, [4]time.Time{}, 5*time.Second)
	if table.Game.Actor != 1 || table.Game.Phase != 'd' {
		t.Fatal("an expired pon must pass")
	}
	table = offer()
	table.Advance(start.Add(5*time.Second), 4, [4]time.Time{2: start}, 5*time.Second)
	if table.Game.Pending != 2 {
		t.Fatal("only the disconnected seat should pass after five seconds")
	}
}

func TestSeatKeysStayBoundAcrossTurns(t *testing.T) {
	now := time.Now()
	keys := [4]byte{2, 3, 2, 3}
	table := DealForSeats(keys, now)
	for seat, key := range keys {
		if table.Packet(seat, false, now)[3] != key {
			t.Fatal("seat received another client's wire key")
		}
		cmd := make([]byte, MoveBytes)
		cmd[0], cmd[4], cmd[8] = byte(seat+1), keys[(seat+1)%4], 'J'
		le.PutUint32(cmd[12:], table.Game.Serial)
		if table.Move(seat, cmd, now) {
			t.Fatal("wrong wire key accepted", seat)
		}
	}
}
