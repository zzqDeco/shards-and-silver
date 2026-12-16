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

func allTied(scores [seats]uint32) bool {
	for _, score := range scores[1:] {
		if score != scores[0] {
			return false
		}
	}
	return true
}

// One Glicko-1 rating period per match. Compare each seat to all opponents
// using pre-match values and one table's worth of total evidence.
func rerate(before [seats]rating, scores [seats]uint32, seat int, now time.Time) rating {
	r := before[seat]
	if allTied(scores) {
		return r
	}
	const q = math.Ln10 / 400
	rd := r.deviation(now)
	precision := 1 / (rd * rd)
	var gradient, actual, expected float64
	const weight = 1.0 / (seats - 1)
	var wins, losses int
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
			wins++
		}
		if scores[seat] < scores[j] {
			a = 0
			losses++
		}
		actual += a * weight
		expected += e * weight
		gradient += q * g * (a - e) * weight
		precision += q * q * g * g * e * (1 - e) * weight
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
	switch {
	case wins == seats-1:
		change = min(40, max(6, change))
	case losses == seats-1:
		change = min(-6, max(-40, change))
	case losses == 0:
		change = min(24, max(0, change))
	case wins == 0:
		change = min(0, max(-24, change))
	default: // second, third, or a tie in the middle
		change = min(12, max(-12, change))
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
func selectGroup(line []*player, now time.Time) [seats]*player {
	var best [seats]*player
	gap := math.Inf(1)
	for i, a := range line {
		for j := i + 1; j < len(line); j++ {
			b := line[j]
			if !compatible(a, b, now) {
				continue
			}
			for k := j + 1; k < len(line); k++ {
				c := line[k]
				if !compatible(a, c, now) || !compatible(b, c, now) {
					continue
				}
				for _, d := range line[k+1:] {
					if !compatible(a, d, now) || !compatible(b, d, now) || !compatible(c, d, now) {
						continue
					}
					spread := max(a.skill, b.skill, c.skill, d.skill) - min(a.skill, b.skill, c.skill, d.skill)
					if spread < gap {
						best = [seats]*player{a, b, c, d}
						gap = spread
					}
				}
			}
		}
		if best[0] != nil {
			break
		}
	}
	return best
}
