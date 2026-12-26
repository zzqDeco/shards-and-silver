package riichi

import (
	"math/bits"
	"reflect"
	"slices"
	"testing"
)

// Check the physical inventory, including claimed discards and dead-wall
// replacements, on every transition of a complete live match.
func verifyTable(t *testing.T, g *Game) {
	t.Helper()
	var inventory [34]int
	for _, v := range g.wall[g.head : g.head+g.Remaining] {
		inventory[v]++
	}
	for _, v := range g.wall[liveEnd:] {
		inventory[v]++
	}
	total := 1000 * g.Sticks
	for seat, h := range g.Hands {
		total += g.Scores[seat]
		count := len(g.Melds[seat]) * 3
		for i, n := range h {
			inventory[i] += int(n)
			count += int(n)
		}
		want := 13
		if seat == g.Actor && (g.Phase == 'd' || (g.Phase == 'r' && (g.Offer == 'a' || g.Offer == 'k'))) {
			want++
		}
		if !g.IsDone() && count != want {
			t.Fatalf("seat %d has %d effective tiles, expected %d", seat, count, want)
		}
		if len(g.Rivers[seat]) != len(g.Called[seat]) {
			t.Fatal("river out of sync")
		}
		for i, v := range g.Rivers[seat] {
			if !g.Called[seat][i] {
				inventory[v]++
			}
		}
		for _, m := range g.Melds[seat] {
			switch m.Kind {
			case 'p':
				inventory[m.Tile] += 3
			case 'a', 'k':
				inventory[m.Tile] += 4
			case 'c':
				for k := range 3 {
					inventory[int(m.Tile)+k]++
				}
			default:
				t.Fatalf("unknown meld: %+v", m)
			}
		}
		if (len(g.Actions(seat)) != 0) != (g.Pending&(1<<seat) != 0) {
			t.Fatal("seat has no legal reply")
		}
	}
	if total != 100000 {
		t.Fatalf("scores %+v, sticks %d", g.Scores, g.Sticks)
	}
	for tile, n := range inventory {
		if n != 4 {
			t.Fatalf("tile %d occurs %d times after serial %d", tile, n, g.Serial)
		}
	}
}

func play(t *testing.T, g *Game, seat int, kind, tile byte) {
	t.Helper()
	if err := g.Apply(seat, kind, tile); err != nil {
		t.Fatalf("seat %d cannot play %c %d, actions %+v", seat, kind, tile, g.Actions(seat))
	}
}

func TestEastMatchToCompletion(t *testing.T) {
	for mode := range 4 {
		g := New()
		if g.Remaining != 69 || len(g.Dora) != 1 || g.Actor != g.Dealer {
			t.Fatal("opening deal")
		}
		turns := 0
		for !g.IsDone() {
			verifyTable(t, g)
			turns++
			if g.Pending == 0 || turns > 3000 {
				t.Fatalf("stalled at hand %d, serial %d", g.Hand, g.Serial)
			}
			seat := bits.TrailingZeros8(g.Pending)
			if mode%2 == 1 {
				seat = 7 - bits.LeadingZeros8(g.Pending)
			}
			serial := g.Serial
			partial := bits.OnesCount8(g.Pending) > 1
			options := g.Actions(seat)
			if mode == 0 {
				if err := g.Timeout(seat); err != nil {
					t.Fatal(err)
				}
			} else {
				// Try wins, kans, riichi and calls; vary the legal discard.
				move := options[(turns*mode)%len(options)]
				for _, a := range options {
					if a.Kind == 'w' || a.Kind == 't' {
						move = a
						break
					}
					if a.Kind != 'd' && a.Kind != 'x' {
						move = a
					}
				}
				play(t, g, seat, move.Kind, move.Tile)
			}
			if !partial {
				serial++
			}
			if g.Serial != serial {
				t.Fatal("wrong serial across claim window")
			}
		}
		verifyTable(t, g)
		if g.LastResult.Hand != 3 || g.Sticks != 0 || g.Pending != 0 || g.Timeout(0) != ErrIllegalAction {
			t.Fatal("incomplete final settlement")
		}
	}
}

func TestRejectOutOfTurnAndForgedChoices(t *testing.T) {
	g := New()
	other := (g.Actor + 1) % 4
	g.Actions(g.Actor)[0] = Action{'w', NoTile}
	if g.Apply(-1, 'd', 0) == nil || g.Apply(4, 'd', 0) == nil || g.Apply(other, 'd', g.Draw) == nil ||
		g.Apply(g.Actor, 'w', NoTile) == nil || g.Apply(g.Actor, 'd', NoTile) == nil || g.Timeout(other) == nil || g.Serial != 1 {
		t.Fatal("accepted forged command")
	}
	verifyTable(t, g)
	draw := g.Draw
	if err := g.Timeout(g.Actor); err != nil || g.Rivers[g.Dealer][0] != draw {
		t.Fatal("timeout must discard the draw")
	}
}

// A focused position can leave uninvolved seats empty. The match test
// above uses a real wall and all four complete hands.
func position() *Game {
	start := [4]int{25000, 25000, 25000, 25000}
	return &Game{Hand: 3, Dealer: 0, Remaining: 22, Serial: 9, Scores: start, start: start,
		Dora: []byte{32}, ura: []byte{32}, RiichiAt: [4]int{-1, -1, -1, -1}}
}

const tenpaiHand = "123m123456p1234s"
const whiteWait = "12345m123p66s555z"
const chiHand = "4567m36p2478s123z"
const ponHand = "66m138p12579s124z"

func throwSix(t *testing.T, g *Game, kind byte) {
	t.Helper()
	g.Hands[0] = scoreTiles(tenpaiHand)
	g.Hands[0][5]++
	g.turn(0, 5, false, 0)
	play(t, g, 0, kind, 5)
}

func TestAllReactionOrdersRonBeatsPonAndChi(t *testing.T) {
	var last ResultInfo
	for _, order := range [][3]int{{1, 2, 3}, {1, 3, 2}, {2, 1, 3}, {2, 3, 1}, {3, 1, 2}, {3, 2, 1}} {
		g := position()
		g.Honba = 2
		g.Hands[1] = scoreTiles(chiHand)
		g.Hands[2] = scoreTiles(ponHand)
		g.Hands[3] = scoreTiles(whiteWait)
		throwSix(t, g, 'r')
		if g.Pending != 14 || g.Phase != 'r' {
			t.Fatalf("wrong eligible seats %b", g.Pending)
		}
		plays := [4]Action{1: {'c', 3}, 2: {'p', 5}, 3: {'w', 5}}
		for step, seat := range order {
			a := plays[seat]
			play(t, g, seat, a.Kind, a.Tile)
			if step < 2 && (g.Serial != 10 || g.Phase != 'r' || g.Apply(seat, 'x', NoTile) == nil || len(g.Actions(seat)) != 0) {
				t.Fatal("partial reply leaked a transition or allowed a second choice")
			}
		}
		res := g.LastResult
		if !g.IsDone() || res.Winners != 8 || res.From != 0 || res.Tile != 5 || res.Kind != 'w' ||
			res.Delta != [4]int{-1900, 0, 0, 1900} || res.Sticks != 0 || g.Riichi[0] || g.RiichiAt[0] != -1 {
			t.Fatalf("ron on riichi declaration: %+v", res)
		}
		if last.Kind != 0 && !reflect.DeepEqual(last, res) {
			t.Fatal("network order changed payout")
		}
		last = res
	}
}

func TestConcurrentRonDepositsAndHonba(t *testing.T) {
	g := position()
	g.Hands[1] = scoreTiles("45m123789p11s666z")
	g.Hands[3] = scoreTiles(whiteWait)
	g.Honba = 1
	g.Sticks = 1
	g.Scores[2] -= 1000
	g.start = g.Scores
	throwSix(t, g, 'd')
	play(t, g, 3, 'w', 5)
	play(t, g, 1, 'w', 5)
	res := g.LastResult
	if !g.IsDone() || res.Winners != 10 || res.Delta != [4]int{-3200, 2600, 0, 1600} {
		t.Fatalf("double ron: %+v", res)
	}
}

func TestPonPriorityAndSwapBan(t *testing.T) {
	for _, pon := range []bool{true, false} {
		g := position()
		g.Hands[1] = scoreTiles(chiHand)
		g.Hands[2] = scoreTiles(ponHand)
		throwSix(t, g, 'd')
		play(t, g, 1, 'c', 3)
		caller := 1
		if pon {
			caller = 2
			play(t, g, 2, 'p', 5)
		} else if err := g.Timeout(2); err != nil {
			t.Fatal(err)
		}
		if g.Actor != caller || g.Draw != NoTile || !g.Called[0][0] || len(g.Melds[caller]) != 1 ||
			g.Melds[caller][0].From != 0 || g.Apply(caller, 'd', 5) == nil {
			t.Fatal("invalid meld or same-tile swap")
		}
		if err := g.Timeout(caller); err != nil || len(g.Rivers[caller]) != 1 {
			t.Fatal("forced discard after call")
		}
	}
	h := scoreTiles("345m")
	if _, _, ok := afterCall(h, Action{'c', 3}, 5); ok {
		t.Fatal("must not offer chi with only forbidden 3m left")
	}
	h = scoreTiles("789m")
	if _, _, ok := afterCall(h, Action{'c', 5}, 5); ok {
		t.Fatal("must not offer chi with only forbidden 9m left")
	}
}

func TestFuritenIncludesCalledTilesAndYakulessPass(t *testing.T) {
	g := position()
	g.Hands[3] = scoreTiles(whiteWait)
	g.Rivers[3], g.Called[3] = []byte{2}, []bool{true}
	throwSix(t, g, 'd')
	if !g.Furiten(3) || g.Phase != 'd' {
		t.Fatal("discarded 3m must also block ron on 6m")
	}
	for _, declared := range []bool{false, true} {
		g := position()
		g.Hands[3] = scoreTiles("12345m123p44466s")
		g.Riichi[3] = declared
		throwSix(t, g, 'd')
		if declared {
			play(t, g, 3, 'x', NoTile)
		}
		if !g.Furiten(3) {
			t.Fatal("unclaimed completion not recorded")
		}
		g.wall[g.head] = 14
		g.draw(3, false)
		if g.Furiten(3) != declared {
			t.Fatal("missed ron must persist only after riichi")
		}
	}
}

func TestRiichiStakeLockAndInterruption(t *testing.T) {
	g := position()
	throwSix(t, g, 'r')
	if !g.Riichi[0] || !g.doubled[0] || !g.ippatsu[0] || g.Scores[0] != 24000 || g.Sticks != 1 {
		t.Fatal("riichi declaration")
	}
	g.wall[g.head] = 29
	g.draw(0, false)
	if !slices.Equal(g.Actions(0), []Action{{'d', 29}}) {
		t.Fatal("riichi must lock the hand")
	}
	play(t, g, 0, 'd', 29)
	if g.ippatsu[0] {
		t.Fatal("ippatsu expired")
	}
	g = position()
	g.Hands[2] = scoreTiles(ponHand)
	throwSix(t, g, 'r')
	play(t, g, 2, 'p', 5)
	if g.ippatsu[0] || !g.Riichi[0] || g.Sticks != 1 {
		t.Fatal("pon interrupts ippatsu but not riichi")
	}
	for _, shortWall := range []bool{false, true} {
		g = position()
		if shortWall {
			g.Remaining = 3
		} else {
			g.Scores[0] = 900
		}
		g.Hands[0] = scoreTiles(tenpaiHand)
		g.Hands[0][5]++
		g.turn(0, 5, false, 0)
		if g.Apply(0, 'r', 5) == nil {
			t.Fatal("invalid riichi allowed")
		}
	}
}

func TestKanReplacementAndRobbery(t *testing.T) {
	g := position()
	g.Hands[2] = scoreTiles("666m123p123m1235s")
	g.wall[liveEnd] = 22
	g.wall[liveEnd+6] = 31
	throwSix(t, g, 'd')
	play(t, g, 2, 'k', 5)
	if g.Actor != 2 || g.Remaining != 21 || g.Draw != 22 || !slices.Equal(g.Dora, []byte{32, 31}) ||
		!g.Called[0][0] || !g.rinshan {
		t.Fatal("incorrect replacement draw")
	}
	play(t, g, 2, 't', 22)
	if !slices.Contains(g.LastResult.Results[2].Yaku, "rinshan") {
		t.Fatal("replacement win")
	}
	g = position()
	g.Melds[0] = []Meld{{'p', 5, 1}}
	g.Hands[0] = scoreTiles("6m123p123789s1z")
	g.Hands[3] = scoreTiles(whiteWait)
	g.turn(0, 5, false, 0)
	play(t, g, 0, 'k', 5)
	if g.Pending != 8 || g.Offer != 'k' {
		t.Fatal("missing chankan window")
	}
	play(t, g, 3, 'w', 5)
	if len(g.Dora) != 1 || g.Melds[0][0].Kind != 'p' || !slices.Contains(g.LastResult.Results[3].Yaku, "chankan") {
		t.Fatal("robbery completed a kan")
	}
	g = position()
	g.Hands[0] = scoreTiles("1111m123p123789s1z")
	g.Hands[3] = scoreTiles("9m19p19s11234567z")
	g.turn(0, 0, false, 0)
	play(t, g, 0, 'a', 0)
	play(t, g, 3, 'w', 0)
	if !slices.Contains(g.LastResult.Results[3].Yaku, "kokushi") || len(g.Dora) != 1 {
		t.Fatal("closed kan robbery")
	}
}

func TestLockedKanRejectsAlternativeSequences(t *testing.T) {
	g := position()
	g.Riichi[0] = true
	g.Hands[0] = scoreTiles("1112222333m456p8s")
	g.turn(0, 1, false, 0)
	if g.Apply(0, 'a', 1) == nil {
		t.Fatal("three identical runs can also form triplets")
	}
	g.Hands[0] = scoreTiles("1111z123m123p1238s")
	g.turn(0, 27, false, 0)
	play(t, g, 0, 'a', 27)
	if len(g.Melds[0]) != 1 || !g.Riichi[0] || g.ippatsu[0] {
		t.Fatal("valid locked kan")
	}
}

func TestExhaustiveDrawsAndDealerRotation(t *testing.T) {
	for ready := range 5 {
		g := position()
		g.Remaining = 0
		g.Hand = 1
		for seat := range 4 {
			g.Hands[seat] = scoreTiles("123m456p23578s13z")
			if seat < ready {
				g.Hands[seat] = scoreTiles(tenpaiHand)
			}
		}
		g.Hands[0][5]++
		g.turn(0, 5, false, 0)
		play(t, g, 0, 'd', 5)
		res := g.LastResult
		if res.Tenpai != (1<<ready)-1 || res.Kind != 'e' || g.Honba != 1 || (g.Dealer == 0) != (ready > 0) {
			t.Fatalf("ready count %d settlement: %+v", ready, res)
		}
		for seat, amount := range res.Delta {
			want := 0
			if ready > 0 && ready < 4 {
				want = -3000 / (4 - ready)
				if seat < ready {
					want = 3000 / ready
				}
			}
			if amount != want {
				t.Fatalf("expected %d, got %d", want, amount)
			}
		}
	}
}

func TestTsumoPaymentAndResponsibility(t *testing.T) {
	g := position()
	g.Honba = 1
	g.payment(1, Result{Base: 320}, true)
	if g.Scores != [4]int{24200, 26800, 24500, 24500} {
		t.Fatalf("round each tsumo share: %v", g.Scores)
	}
	for _, tsumo := range []bool{true, false} {
		g = position()
		g.Honba = 1
		g.Melds[1] = []Meld{{'p', 31, 2}, {'p', 32, 0}, {'k', 33, 3}}
		g.payment(1, Result{Base: 8000, Yakuman: 1, Yaku: []string{"daisangen"}}, tsumo)
		want := [4]int{8700, 57300, 25000, 9000}
		if tsumo {
			want = [4]int{25000, 57300, 25000, -7300}
		}
		if g.Scores != want {
			t.Fatalf("liability: %v", g.Scores)
		}
	}
}

func TestLastTileOnlyAllowsWinAndPass(t *testing.T) {
	g := position()
	g.Remaining = 0
	g.Hands[1] = scoreTiles(chiHand)
	g.Hands[2] = scoreTiles(ponHand)
	g.Hands[3] = scoreTiles("12345m123p44466s")
	throwSix(t, g, 'd')
	if g.Pending != 8 || !slices.Equal(g.Actions(3), []Action{{'w', 5}, {'x', NoTile}}) {
		t.Fatal("last discard must exclude calls")
	}
	play(t, g, 3, 'w', 5)
	if !slices.Contains(g.LastResult.Results[3].Yaku, "houtei") {
		t.Fatal("missing last discard win")
	}
}

func TestKanLimitsAndDealerWin(t *testing.T) {
	g := position()
	g.Remaining = 4
	g.Hands[0] = scoreTiles("1111222333444m5p")
	copy(g.wall[liveEnd:], []byte{1, 2, 3, 13, 32, 32, 18, 19, 20, 21, 22, 23, 24, 25})
	g.turn(0, 0, false, 0)
	for i := range 4 {
		play(t, g, 0, 'a', byte(i))
	}
	if g.canKan() || len(g.Dora) != 5 || len(g.ura) != 5 || g.Draw != 13 || len(g.Melds[0]) != 4 || g.Remaining != 0 {
		t.Fatal("kan capacity")
	}
	play(t, g, 0, 't', 13)
	if g.IsDone() || g.Hand != 3 || g.Dealer != 0 || g.Honba != 1 ||
		!slices.Contains(g.LastResult.Results[0].Yaku, "suukantsu") || g.LastResult.Winners != 1 {
		t.Fatalf("dealer repeat: %+v", g.LastResult)
	}
	g = position()
	g.Melds[1] = []Meld{{'p', 5, 3}}
	g.Hands[1] = scoreTiles("6m123p123789s1z")
	g.wall[liveEnd] = 27
	g.turn(1, 5, false, 0)
	play(t, g, 1, 'k', 5)
	if g.Melds[1][0] != (Meld{'k', 5, 3}) || g.Draw != 27 {
		t.Fatal("added kan must preserve the first feeder")
	}
}

func TestFinalDrawAwardsOutstandingDeposits(t *testing.T) {
	// With Hand=3, Dealer=0, starting East was seat (0-3+4)%4 = 1.
	// Seats 0, 1, 2 tie at 25,000, so starting East (seat 1) wins the deposits.
	g := position()
	g.Sticks = 2
	g.Scores[3] -= 2000
	g.start = g.Scores
	g.Remaining = 0
	for i := range 4 {
		g.Hands[i] = scoreTiles("123m456p23578s13z")
	}
	g.Hands[0][5]++
	g.turn(0, 5, false, 0)
	play(t, g, 0, 'd', 5)
	if !g.IsDone() || g.LastResult.Kind != 'e' || g.LastResult.Sticks != 2 || g.Sticks != 0 ||
		g.Scores != [4]int{25000, 27000, 25000, 23000} {
		t.Fatalf("final pool (startEast=1): scores=%v res=%+v", g.Scores, g.LastResult)
	}

	// With Hand=3, Dealer=1, starting East=2, South=3, West=0, North=1.
	// If starting East (2) is behind and South (3) ties with West (0), South (3) wins.
	g = position()
	g.Dealer = 1
	g.Sticks = 1
	g.Scores = [4]int{26000, 24000, 23000, 26000}
	g.start = g.Scores
	g.Remaining = 0
	for i := range 4 {
		g.Hands[i] = scoreTiles("123m456p23578s13z")
	}
	g.Hands[1][5]++
	g.turn(1, 5, false, 0)
	play(t, g, 1, 'd', 5)
	if !g.IsDone() || g.Sticks != 0 || g.Scores != [4]int{26000, 24000, 23000, 27000} {
		t.Fatalf("final pool (startEast=2, South beats West): scores=%v res=%+v", g.Scores, g.LastResult)
	}
}
