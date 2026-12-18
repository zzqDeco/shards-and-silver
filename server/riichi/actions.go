package riichi

import "slices"

func (g *Game) score(seat int, hand [34]byte, tile byte, tsumo bool) Result {
	c := Conditions{
		Seat: 27 + byte((seat-g.Dealer+4)%4), Round: 27, Win: tile, Tsumo: tsumo,
		Riichi: g.Riichi[seat], DoubleRiichi: g.doubled[seat], Ippatsu: g.ippatsu[seat],
		Chankan: !tsumo && (g.Offer == 'a' || g.Offer == 'k'), Rinshan: tsumo && g.rinshan,
		First: tsumo && len(g.Rivers[seat]) == 0 && !g.interrupted,
		Last:  g.Remaining == 0 && !(tsumo && g.rinshan), Dora: g.Dora,
	}
	if g.Riichi[seat] {
		c.Ura = g.ura
	}
	return Score(hand, g.Melds[seat], c)
}

// Furiten is a restriction on ron, not on tsumo. A called discard remains
// in the river for this test. A missed structural wait counts even without
// a yaku. The next draw or call clears it unless already in riichi.
func (g *Game) Furiten(seat int) bool {
	if seat < 0 || seat >= 4 {
		return false
	}
	if g.missed[seat] {
		return true
	}
	h := g.Hands[seat]
	if g.Phase == 'd' && seat == g.Actor && g.Draw != NoTile {
		h[g.Draw]--
	}
	for _, tile := range Waits(h, g.Melds[seat]) {
		if slices.Contains(g.Rivers[seat], tile) {
			return true
		}
	}
	return false
}

func (g *Game) onTurn(seat int, forbidden uint64) []Action {
	h, melds := g.Hands[seat], g.Melds[seat]
	canDeclare := !g.Riichi[seat] && g.Draw != NoTile && g.Scores[seat] >= 1000 && g.Remaining >= 4
	for _, m := range melds {
		if m.Kind != 'a' {
			canDeclare = false
		}
	}
	var options []Action
	for i, n := range h {
		t := byte(i)
		if n == 0 || forbidden&(1<<t) != 0 || (g.Riichi[seat] && g.Draw != t) {
			continue
		}
		options = append(options, Action{'d', t})
		if canDeclare {
			h[t]--
			if Tenpai(h, melds) {
				options = append(options, Action{'r', t})
			}
			h[t]++
		}
	}
	if g.Draw == NoTile {
		return options
	}
	g.tsumo = g.score(seat, h, g.Draw, true)
	if g.tsumo.Base > 0 {
		options = append(options, Action{'t', g.Draw})
	}
	if !g.canKan() {
		return options
	}
	for i, n := range h {
		if n == 4 && (!g.Riichi[seat] || g.lockedKan(seat, byte(i))) {
			options = append(options, Action{'a', byte(i)})
		}
	}
	for _, m := range melds {
		if m.Kind == 'p' && h[m.Tile] != 0 {
			options = append(options, Action{'k', m.Tile})
		}
	}
	return options
}

func (g *Game) canKan() bool { return g.Remaining > 0 && len(g.Dora) < 5 }

// Riichi fixes both the wait and its interpretation. A drawn fourth copy
// may become a kan only if every winning form used the original triplet.
func (g *Game) lockedKan(seat int, tile byte) bool {
	if tile != g.Draw {
		return false
	}
	h, melds := g.Hands[seat], g.Melds[seat]
	h[tile]--
	before := Waits(h, melds)
	for _, wait := range before {
		h[wait]++
		alternative := forms(h, melds, func(f form) bool {
			for _, m := range f.groups[len(melds):] {
				if m.Kind == 'p' && m.Tile == tile {
					return false
				}
			}
			return true
		})
		if alternative {
			return false
		}
		h[wait]--
	}
	h[tile] = 0
	after := Waits(h, append(slices.Clone(melds), Meld{'a', tile, seat}))
	return len(before) != 0 && slices.Equal(before, after)
}

func (g *Game) reactions(seat int) []Action {
	var options []Action
	t := g.Last
	h := g.Hands[seat]
	h[t]++
	if complete(h, g.Melds[seat]) {
		result := g.score(seat, h, t, false)
		// Only thirteen orphans can rob a closed kan.
		if g.Offer != 'a' || slices.Contains(result.Yaku, "kokushi") {
			g.couldComplete[seat] = true
			if result.Base > 0 && !g.Furiten(seat) {
				g.ron[seat] = result
				options = append(options, Action{'w', t})
			}
		}
	}
	h[t]--
	if !g.Riichi[seat] && g.Remaining > 0 && g.Offer != 'a' && g.Offer != 'k' {
		add := func(a Action) {
			if _, _, allowed := afterCall(h, a, t); allowed {
				options = append(options, a)
			}
		}
		if h[t] >= 2 {
			add(Action{'p', t})
		}
		if h[t] == 3 && g.canKan() {
			options = append(options, Action{'k', t})
		}
		if seat == (g.Actor+1)%4 && t < 27 {
			first := t - t%9
			for start := max(t, first+2) - 2; start <= min(t, first+6); start++ {
				add(Action{'c', start})
			}
		}
	}
	if len(options) > 0 {
		options = append(options, Action{'x', NoTile})
	}
	return options
}

// Compute the post-call hand and disallow kuikae: discarding the claimed
// tile, or the opposite end of a run using the same two concealed tiles.
// Do not offer a call that leaves no permissible discard.
func afterCall(h [34]byte, a Action, t byte) ([34]byte, uint64, bool) {
	ban := uint64(1) << t
	if a.Kind == 'p' {
		h[t] -= 2
	} else {
		for i := a.Tile; i < a.Tile+3; i++ {
			if i == t {
				continue
			}
			if h[i] == 0 {
				return h, 0, false
			}
			h[i]--
		}
		if t == a.Tile && t%9 < 6 {
			ban |= 1 << (t + 3)
		}
		if t == a.Tile+2 && t%9 > 2 {
			ban |= 1 << (t - 3)
		}
	}
	for i, n := range h {
		if n > 0 && ban&(1<<i) == 0 {
			return h, ban, true
		}
	}
	return h, ban, false
}
