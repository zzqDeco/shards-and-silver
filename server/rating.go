package main

import (
	"math"
	"time"
)

const placements = 5
const day = 24 * time.Hour

// Only publicRank leaves the server. LP is cumulative across divisions.
type publicRank struct{ LP, Played uint32 }
type rating struct {
	publicRank
	MMR, RD float64
	Last    time.Time
}

func (r rating) deviation(now time.Time) float64 {
	days := max(0, now.Sub(r.Last)/day)
	return min(200, math.Sqrt(r.RD*r.RD+225*float64(days)))
}
func target(mmr float64) float64 { return max(0, 1.5*(mmr-1100)) }

// Glicko-1, with both comparisons in one rating period. Each has half
// weight because the two results come from the same three-way contest.
// All players are evaluated against the same pre-match ratings.
func rerate(before [3]rating, scores [3]uint32, seat int, now time.Time) rating {
	r := before[seat]
	if scores[0] == scores[1] && scores[1] == scores[2] {
		return r
	}
	const q = math.Ln10 / 400
	rd := r.deviation(now)
	precision := 1 / (rd * rd)
	var gradient, actual, expected float64
	for j, opp := range before {
		if seat == j {
			continue
		}
		spread := q * opp.deviation(now) / math.Pi
		g := 1 / math.Sqrt(1+3*spread*spread)
		e := 1 / (1 + math.Exp(-q*g*(r.MMR-opp.MMR)))
		a := 0.5
		if scores[seat] > scores[j] {
			a = 1
		}
		if scores[seat] < scores[j] {
			a = 0
		}
		actual += a / 2
		expected += e / 2
		gradient += q * g * (a - e) / 2
		precision += q * q * g * g * e * (1 - e) / 2
	}
	catchup := min(10, max(-10, (target(r.MMR)-float64(r.LP))/25))
	r.MMR += gradient / precision
	r.RD = max(50, 1/math.Sqrt(precision))
	r.Last = now
	r.Played++
	if r.Played < placements {
		return r
	}
	if r.Played == placements {
		// A conservative start until the skill estimate settles.
		r.LP = uint32(math.Round(target(r.MMR - 0.5*r.RD)))
		return r
	}
	change := math.Round(48*(actual-expected) + catchup)
	switch actual {
	case 1:
		change = min(40, max(6, change))
	case .75:
		change = min(24, max(0, change))
	case .5:
		change = min(12, max(-12, change))
	case .25:
		change = min(0, max(-24, change))
	case 0:
		change = min(-6, max(-40, change))
	}
	r.LP = uint32(max(0, min(math.MaxUint32, float64(r.LP)+change)))
	return r
}

func window(p *player, now time.Time) float64 {
	return min(350, 100+50*float64(now.Sub(p.queued)/(15*time.Second)))
}

func compatible(a, b *player, now time.Time) bool {
	return math.Abs(a.skill-b.skill) <= min(window(a, now), window(b, now))
}

// Oldest compatible player first, tightest available group around them.
// Queue size is bounded by the WebSocket connection limit.
func selectTrio(line []*player, now time.Time) [3]*player {
	var best [3]*player
	gap := math.Inf(1)
	for i, a := range line {
		for j := i + 1; j < len(line); j++ {
			b := line[j]
			if !compatible(a, b, now) {
				continue
			}
			for _, c := range line[j+1:] {
				if !compatible(a, c, now) || !compatible(b, c, now) {
					continue
				}
				spread := max(a.skill, b.skill, c.skill) - min(a.skill, b.skill, c.skill)
				if spread < gap {
					best = [3]*player{a, b, c}
					gap = spread
				}
			}
		}
		if best[0] != nil {
			break
		}
	}
	return best
}
