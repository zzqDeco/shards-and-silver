package riichi

import (
	"slices"
	"strings"
	"testing"
)

// scoreTiles uses one-based ranks in m/p/s/z notation for readable examples.
func scoreTiles(s string) (hand [34]byte) {
	start := 0
	for i, c := range s {
		suit := strings.IndexRune("mpsz", c)
		if suit < 0 {
			continue
		}
		for _, rank := range s[start:i] {
			hand[9*suit+int(rank-'1')]++
		}
		start = i + 1
	}
	if start != len(s) {
		panic("missing tile suit")
	}
	return hand
}

func TestStructuralWaits(t *testing.T) {
	for _, tc := range []struct {
		hand  string
		melds []Meld
		want  []byte
	}{
		{"19m19p19s1234567z", nil, []byte{0, 8, 9, 17, 18, 26, 27, 28, 29, 30, 31, 32, 33}},
		{"119m19p19s123456z", nil, []byte{33}},
		{"1122m3344p5566s7z", nil, []byte{33}},
		{"1111m3344p5566s7z", nil, nil}, // A quad cannot count as two pairs.
		{"1112345678999p", nil, []byte{9, 10, 11, 12, 13, 14, 15, 16, 17}},
		{"123m456p789s77p23s", nil, []byte{18, 21}},
		{"456p789s77p23s", []Meld{{Kind: 'a', Tile: 18}}, []byte{21}},
		{"456p789s77p23s", []Meld{{Kind: 'c', Tile: 0}}, []byte{18, 21}},
		{"123m", nil, nil},
	} {
		h := scoreTiles(tc.hand)
		got := Waits(h, tc.melds)
		if !slices.Equal(got, tc.want) || Tenpai(h, tc.melds) != (len(tc.want) > 0) {
			t.Errorf("%s %v waits %v, want %v", tc.hand, tc.melds, got, tc.want)
		}
		for _, tile := range got {
			h[tile]++
			if !complete(h, tc.melds) {
				t.Errorf("%s did not complete on %d", tc.hand, tile)
			}
			h[tile]--
		}
	}
}

func TestScoreHands(t *testing.T) {
	chi := []Meld{{Kind: 'c', Tile: 0}}
	for _, tc := range []struct {
		name, hand    string
		melds         []Meld
		c             Conditions
		han, fu, base int
		names         string
	}{
		{"two-sided ron", "123m45677p234789s", nil, Conditions{Win: 0}, 1, 30, 240, "pinfu"},
		{"pinfu tsumo", "123m45677p234789s", nil, Conditions{Win: 0, Tsumo: true}, 2, 20, 320, "pinfu menzen_tsumo"},
		{"edge", "123m45677p234789s", nil, Conditions{Win: 2, Riichi: true}, 1, 40, 320, "riichi"},
		{"middle", "123m45677p234789s", nil, Conditions{Win: 1, Riichi: true}, 1, 40, 320, "riichi"},
		{"other edge", "123m45677p234789s", nil, Conditions{Win: 24, Riichi: true}, 1, 40, 320, "riichi"},
		{"single", "123m45677p234789s", nil, Conditions{Win: 15, Riichi: true}, 1, 40, 320, "riichi"},
		{"no yaku", "123m45677p234789s", nil, Conditions{Win: 1}, 0, 0, 0, ""},
		{"no yaku even with dora", "45677p234789s", chi, Conditions{Win: 12, Dora: []byte{11}, Red: 1}, 0, 0, 0, ""},
		{"double riichi", "123m45677p234789s", nil, Conditions{Win: 0, Riichi: true, DoubleRiichi: true, Ippatsu: true}, 4, 30, 1920, "pinfu double_riichi ippatsu"},
		{"open tanyao minimum fu", "45677p234678s", []Meld{{Kind: 'c', Tile: 1}}, Conditions{Win: 12}, 1, 30, 240, "tanyao"},
		{"last discard", "45677p234789s", chi, Conditions{Win: 12, Last: true}, 1, 30, 240, "houtei"},
		{"last draw", "45677p234789s", chi, Conditions{Win: 12, Tsumo: true, Last: true}, 1, 30, 240, "haitei"},
		{"rob a kan", "45677p234789s", chi, Conditions{Win: 12, Chankan: true}, 1, 30, 240, "chankan"},
		{"open outside", "123p123789s33z", chi, Conditions{Win: 9}, 2, 30, 480, "chanta sanshoku_doujun"},
		{"closed outside", "123m123p123789s33z", nil, Conditions{Win: 0}, 5, 30, 2000, "pinfu chanta sanshoku_doujun"},
		{"pure outside", "123m12399p123789s", nil, Conditions{Win: 0}, 6, 30, 3000, "pinfu junchan sanshoku_doujun"},
		{"pure straight", "123456789m345p77s", nil, Conditions{Win: 0}, 3, 30, 960, "pinfu ittsu"},
		{"flush", "12312345655789m", nil, Conditions{Win: 0}, 10, 30, 4000, "pinfu iipeikou ittsu chinitsu"},
		{"half flush and double wind", "123456789m11122z", nil, Conditions{Win: 0}, 7, 40, 3000, "honitsu ittsu seat_wind round_wind"},
		{"double wind pair", "111234m234p678s11z", nil, Conditions{Win: 1, Riichi: true}, 1, 50, 400, "riichi"},
		{"single wind pair", "111234m234p678s11z", nil, Conditions{Win: 1, Riichi: true, Seat: 28}, 1, 40, 320, "riichi"},
		{"seven pairs", "1122m3344p5566s77z", nil, Conditions{Win: 33}, 2, 25, 400, "chiitoitsu"},
		{"terminal pairs", "1199m11p99s112233z", nil, Conditions{Win: 29}, 4, 25, 1600, "chiitoitsu honroutou"},
		{"better than seven pairs", "112233m445566p77s", nil, Conditions{Win: 0}, 4, 30, 1920, "pinfu ryanpeikou"},
		{"ron completes run or triplet", "222234m333p666s55z", nil, Conditions{Win: 1}, 2, 50, 800, "sanankou"},
		{"ron opens one triplet", "222m333p444666s55z", nil, Conditions{Win: 1}, 4, 50, 2000, "toitoi sanankou"},
		{"same rank triplets", "123m444p444s55z", []Meld{{Kind: 'p', Tile: 3}}, Conditions{Win: 0}, 2, 40, 640, "sanshoku_doukou"},
		{"small dragons", "123m55566677z", []Meld{{Kind: 'p', Tile: 19}}, Conditions{Win: 0}, 4, 40, 2000, "haku hatsu shousangen"},
		{"open red dragon", "45677p234789s", []Meld{{Kind: 'p', Tile: 33}}, Conditions{Win: 12}, 1, 30, 240, "chun"},
		{"closed kan rinshan", "123m456p789s11z", []Meld{{Kind: 'a', Tile: 4}}, Conditions{Win: 0, Riichi: true, Tsumo: true, Last: true, Ippatsu: true, Rinshan: true, Dora: []byte{3}}, 7, 50, 3000, "riichi menzen_tsumo rinshan dora"},
		{"three kans", "456m33z", []Meld{{Kind: 'k', Tile: 0}, {Kind: 'k', Tile: 10}, {Kind: 'a', Tile: 20}}, Conditions{Win: 3}, 2, 60, 960, "sankantsu"},
		{"suited winds and dragons wrap", "123m456p11155522z", nil, Conditions{Win: 0, Riichi: true, Dora: []byte{8, 30, 33}, Ura: []byte{11}, Red: 1}, 13, 50, 8000, "seat_wind round_wind haku riichi dora ura_dora aka_dora"},
		{"duplicate indicators ignore ura without riichi", "123m45677p234789s", nil, Conditions{Win: 0, Dora: []byte{8, 8}, Ura: []byte{11}}, 3, 30, 960, "pinfu dora"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			got := Score(scoreTiles(tc.hand), tc.melds, tc.c)
			want := strings.Fields(tc.names)
			slices.Sort(want)
			slices.Sort(got.Yaku)
			if got.Han != tc.han || got.Fu != tc.fu || got.Base != tc.base || got.Yakuman != 0 || !slices.Equal(got.Yaku, want) {
				t.Errorf("%s got %+v, want %d han %d fu %d base %v", tc.hand, got, tc.han, tc.fu, tc.base, want)
			}
		})
	}
}

func TestNaturalLimits(t *testing.T) {
	for _, tc := range []struct {
		hand  string
		melds []Meld
		c     Conditions
		names string
	}{
		{"119m19p19s1234567z", nil, Conditions{Win: 0, Riichi: true, Dora: []byte{8}}, "kokushi"},
		// The all-runs interpretation of 111222333m reaches 13 han with dora.
		// The natural yakuman still takes precedence.
		{"111222333m44455p", nil, Conditions{Win: 0, Tsumo: true, Riichi: true, Dora: []byte{8, 0}, Ura: []byte{1, 11}}, "suuankou"},
		{"11123456789999s", nil, Conditions{Win: 26}, "chuuren"},
		{"222m333p444666s55z", nil, Conditions{Win: 1, Tsumo: true}, "suuankou"},
		{"222m333p444666s55z", nil, Conditions{Win: 31}, "suuankou"},
		{"234m55566677722z", nil, Conditions{Win: 1}, "daisangen"},
		{"11122233344455z", nil, Conditions{Win: 31}, "suuankou daisuushii tsuuiisou"},
		{"11223344556677z", nil, Conditions{Win: 33}, "tsuuiisou"},
		{"234m11122233344z", nil, Conditions{Win: 1}, "shousuushii"},
		{"234234666888s66z", nil, Conditions{Win: 19}, "ryuuiisou"},
		{"111999m111p999s99p", nil, Conditions{Win: 0}, "chinroutou"},
		{"22z", []Meld{{Kind: 'k', Tile: 0}, {Kind: 'k', Tile: 10}, {Kind: 'a', Tile: 20}, {Kind: 'k', Tile: 6}}, Conditions{Win: 28}, "suukantsu"},
		{"123m45677p234789s", nil, Conditions{Win: 0, Tsumo: true, First: true}, "tenhou"},
		{"123m45677p234789s", nil, Conditions{Win: 0, Seat: 1, Tsumo: true, First: true}, "chiihou"},
	} {
		got := Score(scoreTiles(tc.hand), tc.melds, tc.c)
		want := strings.Fields(tc.names)
		slices.Sort(got.Yaku)
		slices.Sort(want)
		if got.Base != 8000*len(want) || got.Yakuman != len(want) || got.Han != 0 || got.Fu != 0 || !slices.Equal(got.Yaku, want) {
			t.Errorf("%s got %+v, want %v", tc.hand, got, want)
		}
	}
}

func TestInvalidScores(t *testing.T) {
	for _, tc := range []struct {
		hand  string
		melds []Meld
		c     Conditions
	}{
		{"123m45677p234789s", nil, Conditions{Win: 3, Tsumo: true}},
		{"123m45677p234789s", nil, Conditions{Win: 34, Tsumo: true}},
		{"123m45677p234789s", nil, Conditions{Win: 0, Dora: []byte{34}}},
		{"123m45677p234789s", nil, Conditions{Win: 0, Dora: []byte{0, 1, 2, 3, 4, 5}}},
		{"123m45677p234789s", nil, Conditions{Win: 0, Red: 2}},
		{"123m45677p234789s", nil, Conditions{Win: 0, Round: 31}},
		{"123m45677p23478s", nil, Conditions{Win: 0, Riichi: true}},
		{"45677p234789s", []Meld{{Kind: 'p', Tile: 15}}, Conditions{Win: 12, Last: true}},
		{"45677p234789s", []Meld{{Kind: 'c', Tile: 7}}, Conditions{Win: 12, Last: true}},
		{"45677p234789s", []Meld{{Kind: 'k', Tile: 34}}, Conditions{Win: 12, Last: true}},
		{"45677p234789s", []Meld{{Kind: '?', Tile: 0}}, Conditions{Win: 12, Last: true}},
		{"45677p234789s", []Meld{{Kind: 'c', Tile: 0}}, Conditions{Win: 12, Riichi: true}},
	} {
		if got := Score(scoreTiles(tc.hand), tc.melds, tc.c); got.Base != 0 {
			t.Errorf("invalid hand %+v scored %+v", tc, got)
		}
	}
}

func TestBasicPointThresholds(t *testing.T) {
	for _, tc := range [][3]int{
		{3, 60, 1920}, {3, 70, 2000}, {4, 30, 1920}, {4, 40, 2000}, {5, 20, 2000},
		{6, 20, 3000}, {8, 20, 4000}, {11, 20, 6000}, {13, 20, 8000}, {26, 20, 8000},
	} {
		if got := basicPoints(tc[0], tc[1]); got != tc[2] {
			t.Errorf("%d han %d fu got %d, want %d", tc[0], tc[1], got, tc[2])
		}
	}
}
