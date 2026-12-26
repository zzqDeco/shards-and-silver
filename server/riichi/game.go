// Package riichi runs an authoritative four-seat East match. The server owns
// the wall and all choices. Never send a Game directly to another player.
//
// House format: East only, 25,000 points, no red fives or early draws,
// four remaining draws and a 1,000-point stake required for riichi. Finish
// East 4 after dealer rotation, with no South extension or bankruptcy. See
// EMA 2025 sections 3.3–3.4 for call, multiple-winner and payment rules.
// https://mahjong-europe.org/portal/images/docs/Riichi-rules-2025-EN.pdf
package riichi

import (
	"crypto/rand"
	"errors"
	"math/bits"
	"slices"
)

const (
	NoTile  byte = 255
	liveEnd      = 122 // 136 tiles less the 14-tile dead wall
)

var ErrIllegalAction = errors.New("illegal mahjong action")

// Kind: d discard, r riichi discard, t tsumo, w ron, x pass, c chi, p pon,
// k open or added kan, a closed kan. Chi names the lowest tile of its run.
// Pass takes NoTile. Every other action names the actual tile involved.
type Action struct {
	Kind, Tile byte
}

// ResultInfo survives the automatic deal. Delta includes all deposits from
// the beginning of this hand. Winners and Tenpai are seat masks.
type ResultInfo struct {
	Serial                      uint32
	Kind                        byte // t, w, e (exhaustive draw), or zero before the first result
	Hand, Dealer, Honba, Sticks int
	From                        int // discarder on ron, -1 otherwise
	Tile                        byte
	Winners, Tenpai             byte
	Delta                       [4]int
	Results                     [4]Result
}

// Game is owned by one table's event loop. Hands, Draw and Pending are
// private. A client may see only its hand, its draw and its own options.
type Game struct {
	Serial                                 uint32
	Phase                                  byte // d on turn, r collecting simultaneous responses, e over
	Actor                                  int  // player on turn, or source of the offered tile
	Pending                                byte
	Hand, Dealer, Honba, Sticks, Remaining int
	Scores                                 [4]int
	Hands                                  [4][34]byte
	Rivers                                 [4][]byte
	Called                                 [4][]bool
	Melds                                  [4][]Meld
	Riichi                                 [4]bool
	RiichiAt                               [4]int // river index, -1 if none
	Dora                                   []byte // public indicators only
	Draw, Last                             byte   // NoTile when absent
	Offer                                  byte   // action producing Last during phase r
	LastResult                             ResultInfo

	wall                     [136]byte
	head                     int
	ura                      []byte
	start                    [4]int
	doubled, ippatsu, missed [4]bool
	interrupted, rinshan     bool
	choices                  [4][]Action
	answers                  [4]Action
	ron                      [4]Result
	couldComplete            [4]bool
	tsumo                    Result
}

func New() *Game {
	// Initial dealer is independent of the order in which clients connected.
	var b [1]byte
	rand.Read(b[:])
	g := &Game{Serial: 1, Dealer: int(b[0] & 3), Scores: [4]int{25000, 25000, 25000, 25000}}
	g.deal(shuffle())
	return g
}

// Fisher-Yates with rejection of the incomplete high bucket. crypto/rand.Read
// fills its buffer from the OS and never returns an error on Go 1.24+.
func shuffle() [136]byte {
	var wall [136]byte
	for i := range wall {
		wall[i] = byte(i / 4)
	}
	var buf [192]byte
	left := 0
	for n := len(wall); n > 1; {
		if left == 0 {
			rand.Read(buf[:])
			left = len(buf)
		}
		left--
		k := int(buf[left])
		if k >= 256-256%n {
			continue
		}
		i := k % n
		n--
		wall[n], wall[i] = wall[i], wall[n]
	}
	return wall
}

func (g *Game) deal(wall [136]byte) {
	*g = Game{
		Serial: g.Serial, Dealer: g.Dealer, Hand: g.Hand, Honba: g.Honba, Sticks: g.Sticks,
		Scores: g.Scores, start: g.Scores, LastResult: g.LastResult,
		RiichiAt: [4]int{-1, -1, -1, -1}, wall: wall, Remaining: liveEnd - 52,
	}
	for g.head < 52 {
		g.Hands[(g.Dealer+g.head)%4][wall[g.head]]++
		g.head++
	}
	g.indicator()
	g.draw(g.Dealer, false)
}

// Dead wall slots 0..3 are replacement draws, then five indicator pairs.
func (g *Game) indicator() {
	i := liveEnd + 4 + 2*len(g.Dora)
	g.Dora = append(g.Dora, g.wall[i])
	g.ura = append(g.ura, g.wall[i+1])
}

func (g *Game) draw(seat int, replacement bool) {
	var tile byte
	g.Remaining--
	if replacement {
		slot := liveEnd + len(g.Dora) - 1
		tile = g.wall[slot]
		g.wall[slot] = g.wall[g.head+g.Remaining]
		g.indicator()
	} else {
		tile = g.wall[g.head]
		g.head++
	}
	g.Hands[seat][tile]++
	g.turn(seat, tile, replacement, 0)
}

func (g *Game) turn(seat int, tile byte, replacement bool, forbidden uint64) {
	g.Phase, g.Actor, g.Pending = 'd', seat, 1<<seat
	g.Last, g.Offer, g.Draw, g.rinshan = NoTile, 0, tile, replacement
	if !g.Riichi[seat] {
		g.missed[seat] = false
	}
	g.choices = [4][]Action{}
	g.choices[seat] = g.onTurn(seat, forbidden)
}

func (g *Game) IsDone() bool { return g.Phase == 'e' }

func (g *Game) pending(seat int) bool {
	return seat >= 0 && seat < 4 && g.Pending&(1<<seat) != 0
}

func (g *Game) Actions(seat int) []Action {
	if !g.pending(seat) {
		return nil
	}
	return slices.Clone(g.choices[seat])
}

// Timeout never spends points or decides a win. After a chi/pon there is no
// draw to throw back; use the first legal discard, respecting swap bans.
func (g *Game) Timeout(seat int) error {
	if !g.pending(seat) {
		return ErrIllegalAction
	}
	if g.Phase == 'r' {
		return g.Apply(seat, 'x', NoTile)
	}
	if g.Draw != NoTile {
		return g.Apply(seat, 'd', g.Draw)
	}
	for _, a := range g.choices[seat] {
		if a.Kind == 'd' {
			return g.Apply(seat, a.Kind, a.Tile)
		}
	}
	return ErrIllegalAction
}

// Apply rejects out-of-turn and forged moves without mutating any state.
// A partial response consumes only that seat's opportunity. Do not advance
// the public serial until the whole window has resolved.
func (g *Game) Apply(seat int, kind, tile byte) error {
	a := Action{kind, tile}
	if !g.pending(seat) || !slices.Contains(g.choices[seat], a) {
		return ErrIllegalAction
	}
	if g.Phase == 'r' {
		g.answers[seat] = a
		g.Pending &^= 1 << seat
		if g.Pending == 0 {
			g.Serial++
			g.resolve()
		}
		return nil
	}
	g.Serial++
	switch kind {
	case 't':
		g.win(1<<seat, true)
	case 'd', 'r':
		g.Hands[seat][tile]--
		g.ippatsu[seat] = false
		if kind == 'r' || (g.Riichi[seat] && g.Called[seat][g.RiichiAt[seat]]) {
			g.RiichiAt[seat] = len(g.Rivers[seat])
		}
		g.Rivers[seat] = append(g.Rivers[seat], tile)
		g.Called[seat] = append(g.Called[seat], false)
		g.offer(a)
	case 'k', 'a':
		// A robbed kan must not mutate a meld or turn over another indicator.
		g.offer(a)
	}
	return nil
}

func (g *Game) offer(a Action) {
	g.Phase, g.Pending, g.Draw, g.Offer, g.Last = 'r', 0, NoTile, a.Kind, a.Tile
	g.choices = [4][]Action{}
	g.answers = [4]Action{}
	g.ron = [4]Result{}
	g.couldComplete = [4]bool{}
	for seat := range 4 {
		if seat == g.Actor {
			continue
		}
		g.choices[seat] = g.reactions(seat)
		if len(g.choices[seat]) != 0 {
			g.Pending |= 1 << seat
		}
	}
	if g.Pending == 0 {
		g.resolve()
	}
}

// Every ron outranks every meld. Pon and kan outrank chi, independently
// of network order. A missed structural win also matters without a yaku.
func (g *Game) resolve() {
	actor := g.Actor
	var winners byte
	caller := -1
	for step := 1; step < 4; step++ {
		seat := (actor + step) % 4
		if g.couldComplete[seat] && g.answers[seat].Kind != 'w' {
			g.missed[seat] = true
		}
		switch g.answers[seat].Kind {
		case 'w':
			winners |= 1 << seat
		case 'p', 'k':
			caller = seat
		case 'c':
			if caller < 0 {
				caller = seat
			}
		}
	}
	if winners != 0 {
		if g.Offer == 'r' {
			g.RiichiAt[actor] = -1
		}
		g.win(winners, false)
		return
	}
	switch g.Offer {
	case 'a', 'k':
		g.interrupt()
		if g.Offer == 'a' {
			g.Hands[actor][g.Last] -= 4
			g.Melds[actor] = append(g.Melds[actor], Meld{'a', g.Last, actor})
		} else {
			g.Hands[actor][g.Last]--
			for i, m := range g.Melds[actor] {
				if m.Kind == 'p' && m.Tile == g.Last {
					g.Melds[actor][i].Kind = 'k'
					break
				}
			}
		}
		g.draw(actor, true)
		return
	case 'r':
		// The deposit becomes binding only once the discard survives ron.
		g.Scores[actor] -= 1000
		g.Sticks++
		g.Riichi[actor], g.ippatsu[actor] = true, true
		g.doubled[actor] = !g.interrupted && len(g.Rivers[actor]) == 1
	}
	if caller >= 0 {
		g.interrupt()
		a := g.answers[caller]
		g.Called[actor][len(g.Rivers[actor])-1] = true
		g.Melds[caller] = append(g.Melds[caller], Meld{a.Kind, a.Tile, actor})
		if a.Kind == 'k' {
			g.Hands[caller][a.Tile] -= 3
			g.draw(caller, true)
		} else {
			rest, forbidden, _ := afterCall(g.Hands[caller], a, g.Last)
			g.Hands[caller] = rest
			g.turn(caller, NoTile, false, forbidden)
		}
		return
	}
	if g.Remaining == 0 {
		g.exhaustive()
		return
	}
	g.draw((actor+1)%4, false)
}

func (g *Game) interrupt() {
	g.ippatsu = [4]bool{}
	g.interrupted = true
}

func (g *Game) exhaustive() {
	var ready byte
	for i, h := range g.Hands {
		if Tenpai(h, g.Melds[i]) {
			ready |= 1 << i
		}
	}
	n := bits.OnesCount8(ready)
	if n > 0 && n < 4 {
		for seat := range 4 {
			if ready&(1<<seat) != 0 {
				g.Scores[seat] += 3000 / n
			} else {
				g.Scores[seat] -= 3000 / (4 - n)
			}
		}
	}
	g.end(ResultInfo{Kind: 'e', Tenpai: ready, From: -1, Tile: NoTile, Sticks: g.Sticks})
}

func roundup(points int) int { return (points + 99) / 100 * 100 }

func (g *Game) pay(from, to, amount int) {
	g.Scores[from] -= amount
	g.Scores[to] += amount
}

func (g *Game) win(winners byte, tsumo bool) {
	res := ResultInfo{Kind: 'w', From: g.Actor, Tile: g.Last, Winners: winners, Sticks: g.Sticks}
	if tsumo {
		res.Kind, res.From, res.Tile = 't', -1, g.Draw
		res.Results[g.Actor] = g.tsumo
	} else {
		for seat := range 4 {
			if winners&(1<<seat) != 0 {
				res.Results[seat] = g.ron[seat]
			}
		}
	}
	// The first winning seat after the discarder receives any remaining
	// deposits once each riichi winner has recovered their current stake.
	first := -1
	for i := 1; i <= 4; i++ {
		seat := (g.Actor + i) % 4
		if winners&(1<<seat) == 0 {
			continue
		}
		if first < 0 {
			first = seat
		}
		g.payment(seat, res.Results[seat], tsumo)
		if g.Riichi[seat] {
			g.Scores[seat] += 1000
			g.Sticks--
		}
	}
	g.Scores[first] += 1000 * g.Sticks
	g.Sticks = 0
	g.end(res)
}

// The feeder of the last public set of big dragons or winds is liable
// for that yakuman only. Other stacked limits are paid in the usual way.
func (g *Game) liable(winner int, result Result) int {
	if result.Yakuman == 0 {
		return -1
	}
	dragons, winds := 0, 0
	for _, m := range g.Melds[winner] {
		if m.Kind == 'c' || m.Tile < 27 {
			continue
		}
		if m.Tile >= 31 {
			dragons++
		} else {
			winds++
		}
		if m.Kind == 'a' {
			continue
		}
		if (m.Tile >= 31 && dragons == 3 && slices.Contains(result.Yaku, "daisangen")) ||
			(m.Tile < 31 && winds == 4 && slices.Contains(result.Yaku, "daisuushii")) {
			return m.From
		}
	}
	return -1
}

func (g *Game) payment(winner int, result Result, tsumo bool) {
	scale := 4
	if winner == g.Dealer {
		scale = 6
	}
	base, counter := result.Base, 100*g.Honba
	if payer := g.liable(winner, result); payer >= 0 {
		if !tsumo {
			// The discarder pays the other half plus all counters.
			g.pay(payer, winner, scale*4000)
			base -= 4000
		} else {
			g.pay(payer, winner, scale*8000+300*g.Honba)
			base -= 8000
			counter = 0
		}
	}
	if !tsumo {
		g.pay(g.Actor, winner, roundup(scale*base)+300*g.Honba)
		return
	}
	for seat := range 4 {
		if seat == winner {
			continue
		}
		share := base
		if seat == g.Dealer || winner == g.Dealer {
			share *= 2
		}
		g.pay(seat, winner, roundup(share)+counter)
	}
}

func (g *Game) end(res ResultInfo) {
	res.Serial, res.Dealer, res.Hand, res.Honba = g.Serial, g.Dealer, g.Hand, g.Honba
	repeat := (res.Winners|res.Tenpai)&(1<<g.Dealer) != 0
	done := !repeat && g.Hand == 3
	if done && g.Sticks > 0 {
		// Any unclaimed pool goes to the highest score, breaking ties by
		// starting seat wind order (initial East, South, West, North).
		startEast := (g.Dealer - g.Hand + 4) % 4
		leader := startEast
		for off := 1; off < 4; off++ {
			seat := (startEast + off) % 4
			if g.Scores[seat] > g.Scores[leader] {
				leader = seat
			}
		}
		g.Scores[leader] += 1000 * g.Sticks
		g.Sticks = 0
	}
	for i, score := range g.Scores {
		res.Delta[i] = score - g.start[i]
	}
	g.LastResult = res
	if done {
		g.Phase, g.Pending, g.Draw, g.Last, g.Offer = 'e', 0, NoTile, NoTile, 0
		return
	}
	if repeat || res.Kind == 'e' {
		g.Honba++
	} else {
		g.Honba = 0
	}
	if !repeat {
		g.Hand++
		g.Dealer = (g.Dealer + 1) % 4
	}
	g.deal(shuffle())
}
