package main

import (
	"context"
	"encoding/binary"
	"errors"
	"net/http"
	"strings"
)

// The authority sets the identity, benefit period and price. No user ID, amount, balance or date is accepted in the game protocol.
type profile struct {
	period, offer      uint64
	balance, gift, fee string // exact decimal display strings, no rounding
	claimed, eligible  bool
}

type accounts interface {
	identify(*http.Request) string
	view(context.Context, string, byte) (profile, error)
	// Must atomically check the current period and grant at most once per
	// account and period. A retry returns the current view.
	claim(context.Context, string, byte, uint64) (profile, error)
	// Revalidate all four confirmed offers together at seating.
	authorize(context.Context, uint64, byte, [seats]string, [seats]uint64) error
}

var le = binary.LittleEndian

func (p profile) packet(rank publicRank) ([]byte, error) {
	b := make([]byte, accountBytes)
	b[0] = 'A'
	if p.claimed {
		b[1] |= 1
	}
	if p.eligible {
		b[1] |= 2
	}
	le.PutUint64(b[2:], p.period)
	le.PutUint64(b[10:], p.offer)
	le.PutUint32(b[18:], rank.LP)
	le.PutUint32(b[22:], rank.Played)
	for i, field := range []string{p.balance, p.gift, p.fee} {
		if len(field) == 0 || len(field) > 23 || strings.Count(field, ".") > 1 || field[0] == '.' || field[len(field)-1] == '.' || strings.Trim(field, "0123456789.") != "" {
			return nil, errors.New("invalid display amount")
		}
		copy(b[26+24*i:], field)
	}
	return b, nil
}

func (l *league) handle(ctx context.Context, req *http.Request, p *player, b []byte) ([]byte, bool) {
	if l == nil {
		return []byte{'U'}, false
	}
	// Local sessions can be revoked while the socket is sending its hello.
	// A remote identity has already been verified for the ranked handshake.
	if local, ok := l.accounts.(*house); ok && p.account != "" {
		p.account = local.identify(req)
	}
	if p.account == "" {
		if _, ok := l.accounts.(*house); ok {
			return []byte{'I'}, false
		}
		return []byte{'U'}, false
	}
	layout := b[3]
	if b[1] == 'R' && layout != randomTable {
		return []byte{'X'}, false // no ranked admission for a requested preset
	}
	if b[1] == 'U' {
		joined, retry := l.resume(p, layout, le.Uint64(b[4:]))
		if retry {
			return []byte{'U'}, false
		}
		return nil, joined
	}
	var v profile
	var err error
	if b[1] == 'G' {
		v, err = l.accounts.claim(ctx, p.account, layout, le.Uint64(b[4:]))
	} else {
		v, err = l.accounts.view(ctx, p.account, layout)
	}
	if err != nil {
		return []byte{'U'}, false
	}
	packet, err := v.packet(l.book.lookup(p.account).publicRank)
	if err != nil {
		return []byte{'U'}, false
	}
	if b[1] == 'R' {
		if !v.eligible || v.offer == 0 || le.Uint64(b[4:]) != v.offer {
			return []byte{'X'}, false
		}
		p.offer = v.offer
		return nil, l.queue(p)
	}
	return packet, false
}
