package main

import (
	"cmp"
	"slices"
)

// Scores are actual silver from completed rounds. Use a separate ordering for
// ratings so a forfeiting leader ranks below even an opponent with zero silver.
func standingsOrder(scores [seats]uint32, lost byte) [seats]uint32 {
	for i := range scores {
		if lost&(1<<i) != 0 {
			scores[i] = 0
		} else {
			scores[i]++
		}
	}
	return scores
}

// Split the entire original pot. Equal scores pool their occupied places.
// Rotate indivisible units within a tied group, independent of join timing.
func prizes(id uint64, price int64, scores [seats]uint32, lost byte) [seats]int64 {
	var out [seats]int64
	var order []int
	for i := range scores {
		if lost&(1<<i) == 0 {
			order = append(order, i)
		}
	}
	slices.SortStableFunc(order, func(a, b int) int { return cmp.Compare(scores[b], scores[a]) })
	weights := [seats]int64{10, 6, 4, 0}
	switch len(order) {
	case 0:
		return out
	case 1:
		weights = [seats]int64{20}
	case 2:
		weights = [seats]int64{12, 8}
	}
	// Cumulative boundaries conserve integer tokens even for a different fee.
	var cumulative, paid int64
	for first := 0; first < len(order); {
		end := first
		for end < len(order) && scores[order[end]] == scores[order[first]] {
			cumulative += weights[end]
			end++
		}
		boundary := price * seats * cumulative / 20
		amount := boundary - paid
		group := order[first:end]
		n := int64(len(group))
		start := int(id % uint64(n))
		for j := range group {
			seat := group[(j+start)%len(group)]
			out[seat] = amount / n
			if int64(j) < amount%n {
				out[seat]++
			}
		}
		first, paid = end, boundary
	}
	return out
}
