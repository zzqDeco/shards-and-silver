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
