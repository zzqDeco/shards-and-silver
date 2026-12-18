package riichi

// Hand structure, yaku and maximum-score interpretation follow NPM §§33–45,54–58
// https://npm2001.com/about/regulations/ and EMA 2025 §4
// https://mahjong-europe.org/portal/images/docs/Riichi-rules-2025-EN.pdf
// Online scoring conventions: https://tenhou.net/man/ (ranked and yaku sections).
// Table choices: open tanyao, 4 fu for a double wind pair, no kiriage, counted
// yakuman at 13 han. Distinct natural yakuman stack, each worth one limit.

// Tiles 0..33 are man, pin, sou, then East, South, West, North, White, Green, Red.
// Kind is 'c' (chi, lowest tile), 'p' (pon), 'k' (open kan) or 'a' (closed kan).
type Meld struct {
	Kind byte
	Tile byte
	From int
}

type Conditions struct {
	Seat, Round, Win                     byte // Winds use tile IDs or offsets 0..3.
	Tsumo, Riichi, DoubleRiichi, Ippatsu bool
	Rinshan, Chankan, Last, First        bool   // Last live tile/discard, First uninterrupted initial draw.
	Dora, Ura                            []byte // Indicators, not the bonus tiles themselves.
	Red                                  int    // Number of red fives, including melds.
}

type Result struct {
	Han, Fu, Base, Yakuman int // Base excludes dealer/tsumo multipliers. Yakuman counts natural limits.
	Yaku                   []string
}

type form struct {
	groups  [4]Meld
	pair    byte
	special string
}

func simple(t byte) bool { return t < 27 && t%9 != 0 && t%9 != 8 }

// Reconstruct physical tiles while counting each kan as a three-tile set.
func physicalTiles(hand [34]byte, melds []Meld, want int) ([34]byte, bool) {
	total := len(melds) * 3
	for _, n := range hand {
		total += int(n)
	}
	if total != want {
		return hand, false
	}
	for _, m := range melds {
		t := m.Tile
		if t >= 34 {
			return hand, false
		}
		switch m.Kind {
		case 'c':
			if t >= 27 || t%9 > 6 {
				return hand, false
			}
			hand[t]++
			hand[t+1]++
			hand[t+2]++
		case 'p':
			hand[t] += 3
		case 'k', 'a':
			hand[t] += 4
		default:
			return hand, false
		}
	}
	for _, n := range hand {
		if n > 4 {
			return hand, false
		}
	}
	return hand, true
}

// visit may stop after the first complete interpretation. Predeclared melds
// stay at the front so a winning tile can only complete a concealed group.
func forms(hand [34]byte, melds []Meld, visit func(form) bool) bool {
	if len(melds) == 0 {
		pairs, orphans := 0, 0
		for t, n := range hand {
			if n == 2 {
				pairs++
			}
			if !simple(byte(t)) && n != 0 {
				orphans++
			}
		}
		if pairs == 7 && visit(form{special: "chiitoitsu"}) {
			return true
		}
		if orphans == 13 && pairs == 1 {
			return visit(form{special: "kokushi"})
		}
	}
	var f form
	copy(f.groups[:], melds)
	for t, n := range hand {
		if n < 2 {
			continue
		}
		hand[t] -= 2
		f.pair = byte(t)
		if formGroups(hand, f, len(melds), visit) {
			return true
		}
		hand[t] += 2
	}
	return false
}

func formGroups(hand [34]byte, f form, i int, visit func(form) bool) bool {
	if i == 4 {
		return visit(f)
	}
	// The lowest remaining tile must be a triplet or start a run.
	var t byte
	for hand[t] == 0 {
		t++
	}
	if hand[t] >= 3 {
		hand[t] -= 3
		f.groups[i] = Meld{Kind: 'p', Tile: t}
		if formGroups(hand, f, i+1, visit) {
			return true
		}
		hand[t] += 3
	}
	if t < 27 && t%9 <= 6 && hand[t+1] != 0 && hand[t+2] != 0 {
		hand[t]--
		hand[t+1]--
		hand[t+2]--
		f.groups[i] = Meld{Kind: 'c', Tile: t}
		return formGroups(hand, f, i+1, visit)
	}
	return false
}

// Waits lists structural waits for 13 - 3*len(melds) concealed tiles.
// Yaku, furiten and the number of visible discards do not affect this list.
func Waits(hand [34]byte, melds []Meld) []byte {
	all, ok := physicalTiles(hand, melds, 13)
	if !ok {
		return nil
	}
	var waits []byte
	for t, n := range all {
		if n == 4 {
			continue
		}
		hand[t]++
		if forms(hand, melds, func(form) bool { return true }) {
			waits = append(waits, byte(t))
		}
		hand[t]--
	}
	return waits
}

func Tenpai(hand [34]byte, melds []Meld) bool { return len(Waits(hand, melds)) > 0 }

// Score includes the winning tile in hand but excludes all declared melds.
// Base is zero for a malformed hand or no yaku. The round checks furiten.
func Score(hand [34]byte, melds []Meld, c Conditions) Result {
	all, ok := physicalTiles(hand, melds, 14)
	if c.Seat < 4 {
		c.Seat += 27
	}
	if c.Round < 4 {
		c.Round += 27
	}
	if !ok || c.Win >= 34 || hand[c.Win] == 0 || c.Seat < 27 || c.Seat > 30 || c.Round < 27 || c.Round > 30 {
		return Result{}
	}
	if c.Red < 0 || c.Red > 3 || c.Red > int(all[4]+all[13]+all[22]) {
		return Result{}
	}
	for _, indicators := range [][]byte{c.Dora, c.Ura} {
		if len(indicators) > 5 {
			return Result{}
		}
		for _, t := range indicators {
			if t >= 34 {
				return Result{}
			}
		}
	}
	closed := true
	for _, m := range melds {
		if m.Kind != 'a' {
			closed = false
		}
	}
	if !closed && (c.Riichi || c.DoubleRiichi) {
		return Result{}
	}
	tiles := describeTiles(all, len(melds))
	var best Result
	forms(hand, melds, func(f form) bool {
		consider := func(winGroup int) {
			r := f.evaluate(all, tiles, len(melds), closed, winGroup, c)
			if r.betterThan(best) {
				best = r
			}
		}
		if f.special != "" || c.Win == f.pair {
			consider(-1)
		}
		if f.special == "" {
			for i := len(melds); i < 4; i++ {
				m := f.groups[i]
				if m.Tile == c.Win || m.Kind == 'c' && c.Win > m.Tile && c.Win <= m.Tile+2 {
					consider(i)
				}
			}
		}
		return false
	})
	return best
}

func complete(hand [34]byte, melds []Meld) bool {
	_, ok := physicalTiles(hand, melds, 14)
	return ok && forms(hand, melds, func(form) bool { return true })
}

// Compare payout first. At equal value preserve natural yakuman over a
// counted limit, then prefer the highest han interpretation.
func (r Result) betterThan(other Result) bool {
	if r.Base != other.Base {
		return r.Base > other.Base
	}
	if r.Yakuman != other.Yakuman {
		return r.Yakuman > other.Yakuman
	}
	return r.Han > other.Han || r.Han == other.Han && r.Fu > other.Fu
}

func (r *Result) add(id string, han int) {
	if han == 0 {
		return
	}
	r.Han += han
	r.Yaku = append(r.Yaku, id)
}

func (r *Result) limit(id string) {
	r.Yakuman++
	r.Base += 8000
	r.Yaku = append(r.Yaku, id)
}

func nextDora(t byte) byte {
	switch {
	case t < 27 && t%9 == 8:
		return t - 8
	case t == 30:
		return 27
	case t == 33:
		return 31
	default:
		return t + 1
	}
}

func basicPoints(han, fu int) int {
	switch {
	case han >= 13:
		return 8000
	case han >= 11:
		return 6000
	case han >= 8:
		return 4000
	case han >= 6:
		return 3000
	default:
		return min(2000, fu<<(han+2))
	}
}

// Tile features do not depend on the decomposition or which set won.
type tileFeatures struct {
	honors, onlyHonors, oneSuit, green, gates bool
	simples                                   int
}

func describeTiles(all [34]byte, declared int) tileFeatures {
	var suits byte
	honors, simples, green := false, 0, true
	for t, n := range all {
		if n == 0 {
			continue
		}
		if t >= 27 {
			honors = true
		} else {
			suits |= 1 << (t / 9)
		}
		if simple(byte(t)) {
			simples += int(n)
		}
		switch t {
		case 19, 20, 21, 23, 25, 32: // 23468s and green dragon
		default:
			green = false
		}
	}
	oneSuit := suits == 1 || suits == 2 || suits == 4

	features := tileFeatures{honors: honors, onlyHonors: suits == 0, oneSuit: oneSuit, green: green, simples: simples}
	if oneSuit && !honors && declared == 0 {
		for start := 0; start < 27; start += 9 {
			if all[start] >= 3 && all[start+8] >= 3 && simples >= 7 {
				gates := true
				for _, n := range all[start+1 : start+8] {
					gates = gates && n > 0
				}
				if gates {
					features.gates = true
				}
			}
		}
	}

	return features
}

type groupFeatures struct {
	runs                                            [27]byte
	sets                                            [34]bool
	nRuns, concealed, kans, winds, dragons, extraFu int
	outside                                         bool
}

func (f form) groupsForWin(declared, winGroup int, c Conditions) (g groupFeatures) {
	if f.special != "" {
		return g
	}
	g.outside = !simple(f.pair)

	if f.pair >= 31 {
		g.extraFu += 2
	}
	if f.pair == c.Round {
		g.extraFu += 2
	}
	if f.pair == c.Seat {
		g.extraFu += 2
	}
	if winGroup == -1 {
		g.extraFu += 2 // Single tile pair wait.
	}
	for i, m := range f.groups {
		t := m.Tile
		if m.Kind == 'c' {
			g.runs[t]++
			g.nRuns++
			g.outside = g.outside && (t%9 == 0 || t%9 == 6)
			if i == winGroup && (c.Win == t+1 || t%9 == 0 && c.Win == t+2 || t%9 == 6 && c.Win == t) {
				g.extraFu += 2 // Middle or edge wait.
			}
			continue
		}
		g.sets[t] = true
		if t >= 31 {
			g.dragons++
		} else if t >= 27 {
			g.winds++
		}
		fu := 2
		if simple(t) {
			g.outside = false
		} else {
			fu *= 2
		}
		// A triplet completed by ron is open for fu and sanankou only.
		if m.Kind == 'a' || i >= declared && (c.Tsumo || i != winGroup) {
			g.concealed++
			fu *= 2
		}
		if m.Kind == 'a' || m.Kind == 'k' {
			g.kans++
			fu *= 4
		}
		g.extraFu += fu
	}

	return g
}

func (f form) limits(tiles tileFeatures, g groupFeatures, declared int, c Conditions) (r Result) {
	if c.First && c.Tsumo && declared == 0 {
		if c.Seat == 27 {
			r.limit("tenhou")
		} else {
			r.limit("chiihou")
		}
	}
	if f.special == "kokushi" {
		r.limit("kokushi")
	}
	if g.concealed == 4 {
		r.limit("suuankou")
	}
	if g.dragons == 3 {
		r.limit("daisangen")
	}
	if g.winds == 4 {
		r.limit("daisuushii")
	}
	if g.winds == 3 && f.pair >= 27 && f.pair <= 30 {
		r.limit("shousuushii")
	}
	if g.kans == 4 {
		r.limit("suukantsu")
	}
	if tiles.onlyHonors {
		r.limit("tsuuiisou")
	}
	if !tiles.honors && tiles.simples == 0 {
		r.limit("chinroutou")
	}
	if tiles.green {
		r.limit("ryuuiisou")
	}
	if tiles.gates {
		r.limit("chuuren")
	}
	return r
}

func (f form) evaluate(all [34]byte, tiles tileFeatures, declared int, closed bool, winGroup int, c Conditions) Result {
	g := f.groupsForWin(declared, winGroup, c)
	r := f.limits(tiles, g, declared, c)
	if r.Yakuman != 0 {
		return r
	}

	closedBonus := 0
	if closed {
		closedBonus = 1
	}
	if c.DoubleRiichi {
		r.add("double_riichi", 2)
	} else if c.Riichi {
		r.add("riichi", 1)
	}
	if c.Ippatsu && !c.Rinshan && (c.Riichi || c.DoubleRiichi) {
		r.add("ippatsu", 1)
	}
	if c.Tsumo && closed {
		r.add("menzen_tsumo", 1)
	}
	switch {
	case c.Rinshan && c.Tsumo && g.kans > 0:
		r.add("rinshan", 1)
	case c.Chankan && !c.Tsumo:
		r.add("chankan", 1)
	case c.Last && c.Tsumo:
		r.add("haitei", 1)
	case c.Last:
		r.add("houtei", 1)
	}
	if !tiles.honors && tiles.simples == 14+g.kans {
		r.add("tanyao", 1)
	}
	if tiles.simples == 0 {
		r.add("honroutou", 2)
	}
	if tiles.oneSuit {
		if tiles.honors {
			r.add("honitsu", 2+closedBonus)
		} else {
			r.add("chinitsu", 5+closedBonus)
		}
	}
	if f.special == "chiitoitsu" {
		r.add("chiitoitsu", 2)
		r.Fu = 25
	} else {
		r.scoreGroups(g, f.pair, c, closedBonus, tiles.honors)
	}
	if r.Han == 0 {
		return Result{}
	}
	bonuses := func(indicators []byte) int {
		n := 0
		for _, t := range indicators {
			n += int(all[nextDora(t)])
		}
		return n
	}
	r.add("dora", bonuses(c.Dora))
	if c.Riichi || c.DoubleRiichi {
		r.add("ura_dora", bonuses(c.Ura))
	}
	r.add("aka_dora", c.Red)
	r.Base = basicPoints(r.Han, r.Fu)
	return r
}

func (r *Result) scoreGroups(g groupFeatures, pair byte, c Conditions, closedBonus int, honors bool) {
	closed := closedBonus != 0

	pinfu := closed && g.nRuns == 4 && g.extraFu == 0
	if pinfu {
		r.add("pinfu", 1)
	}
	if closed {
		doubles := 0
		for _, n := range g.runs {
			doubles += int(n / 2)
		}
		if doubles == 2 {
			r.add("ryanpeikou", 3)
		} else if doubles == 1 {
			r.add("iipeikou", 1)
		}
	}
	if g.sets[c.Seat] {
		r.add("seat_wind", 1)
	}
	if g.sets[c.Round] {
		r.add("round_wind", 1)
	}
	if g.sets[31] {
		r.add("haku", 1)
	}
	if g.sets[32] {
		r.add("hatsu", 1)
	}
	if g.sets[33] {
		r.add("chun", 1)
	}
	if g.dragons == 2 && pair >= 31 {
		r.add("shousangen", 2)
	}
	if g.nRuns == 0 {
		r.add("toitoi", 2)
	}
	if g.concealed == 3 {
		r.add("sanankou", 2)
	}
	if g.kans == 3 {
		r.add("sankantsu", 2)
	}
	if g.nRuns > 0 && g.outside {
		if honors {
			r.add("chanta", 1+closedBonus)
		} else {
			r.add("junchan", 2+closedBonus)
		}
	}
	for i := 0; i < 9; i++ {
		if g.runs[i] > 0 && g.runs[i+9] > 0 && g.runs[i+18] > 0 {
			r.add("sanshoku_doujun", 1+closedBonus)
		}
		if g.sets[i] && g.sets[i+9] && g.sets[i+18] {
			r.add("sanshoku_doukou", 2)
		}
	}
	for i := 0; i < 27; i += 9 {
		if g.runs[i] > 0 && g.runs[i+3] > 0 && g.runs[i+6] > 0 {
			r.add("ittsu", 1+closedBonus)
		}
	}
	fu := 20 + g.extraFu
	if c.Tsumo && !pinfu {
		fu += 2
	}
	if !c.Tsumo && closed {
		fu += 10
	}
	if !c.Tsumo && fu == 20 {
		fu = 30
	}
	r.Fu = (fu + 9) / 10 * 10
}
