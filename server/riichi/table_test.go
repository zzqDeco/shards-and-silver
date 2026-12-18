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

func TestReactionDeadline(t *testing.T) {
	start := time.Unix(100, 0)
	offer := func() *Table {
		table := Deal(2, start)
		table.Game = position()
		g := table.Game
		g.Hands[1], g.Hands[2] = scoreTiles(chiHand), scoreTiles(ponHand)
		serial := g.Serial
		throwSix(t, g, 'd')
		table.changed(serial, 0, start)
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
