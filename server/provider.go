package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"io"
	"net"
	"net/http"
	"strings"
	"time"
)

// The configured authority is a private local service. Only it can resolve
// an existing login session to a stable, non-recycled account identifier.
// Never accept a player identifier from the WebSocket or proxy headers.
type provider struct{ client http.Client }

func localProvider(path string) *provider {
	return &provider{http.Client{
		Timeout:       4 * time.Second,
		CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
		Transport: &http.Transport{DialContext: func(ctx context.Context, _, _ string) (net.Conn, error) {
			var d net.Dialer
			return d.DialContext(ctx, "unix", path)
		}},
	}}
}

type request struct {
	Account string   `json:"account,omitempty"`
	Layout  byte     `json:"layout"`
	Period  uint64   `json:"period,omitempty"`
	Match   uint64   `json:"match,omitempty"`
	Players []string `json:"players,omitempty"`
	Offers  []uint64 `json:"offers,omitempty"`
}
type response struct {
	Account                       string
	Period, Offer                 uint64
	Balance, Gift, Fee            string
	Claimed, Eligible, Authorized bool
}

func (p *provider) call(ctx context.Context, action string, v request, session string) (response, error) {
	var res response
	payload, err := json.Marshal(v)
	if err != nil {
		return res, err
	}
	req, err := http.NewRequestWithContext(ctx, "POST", "http://accounts/"+action, bytes.NewReader(payload))
	if err != nil {
		return res, err
	}
	req.Header.Set("Content-Type", "application/json")
	if session != "" {
		req.Header.Set("Authorization", session)
	}
	reply, err := p.client.Do(req)
	if err != nil {
		return res, err
	}
	defer reply.Body.Close()
	if reply.StatusCode != http.StatusOK {
		return res, errors.New("account request declined")
	}
	b, err := io.ReadAll(io.LimitReader(reply.Body, 4097))
	if err != nil || len(b) > 4096 {
		return res, errors.New("invalid account response")
	}
	err = json.Unmarshal(b, &res)
	return res, err
}
func (p *provider) identify(req *http.Request) string {
	auth := req.Header.Values("Authorization")
	if len(auth) != 1 || !strings.HasPrefix(auth[0], "Bearer ") || len(auth[0]) <= 7 {
		return ""
	}
	res, err := p.call(req.Context(), "identify", request{}, auth[0])
	if err != nil || len(res.Account) > 128 || strings.TrimSpace(res.Account) != res.Account {
		return ""
	}
	return res.Account
}
func (p *provider) read(ctx context.Context, action string, q request) (profile, error) {
	v, err := p.call(ctx, action, q, "")
	if err != nil || v.Account != q.Account {
		return profile{}, errors.New("profile unavailable")
	}
	// The legacy authority can authorize an offer, but has no matching
	// refund or prize transaction. Never advertise paid play in this mode.
	free := v.Fee != "" && strings.Trim(v.Fee, "0.") == "" && !strings.HasPrefix(v.Fee, ".") &&
		!strings.HasSuffix(v.Fee, ".") && strings.Count(v.Fee, ".") <= 1
	return profile{v.Period, v.Offer, v.Balance, v.Gift, v.Fee, v.Claimed, v.Eligible && free}, nil
}
func (p *provider) view(ctx context.Context, id string, layout byte) (profile, error) {
	return p.read(ctx, "view", request{Account: id, Layout: layout})
}
func (p *provider) claim(ctx context.Context, id string, layout byte, period uint64) (profile, error) {
	if period == 0 {
		return profile{}, errors.New("no period")
	}
	return p.read(ctx, "claim", request{Account: id, Layout: layout, Period: period})
}
func (p *provider) authorize(ctx context.Context, id uint64, layout byte, ids [seats]string, offers [seats]uint64) error {
	// Recheck the confirmed free offers just before the authority validates
	// them together. A changed quote must never become a paid authorization.
	ctx, cancel := context.WithTimeout(ctx, p.client.Timeout)
	defer cancel()
	for i, account := range ids {
		v, err := p.view(ctx, account, layout)
		if err != nil || !v.eligible || v.offer == 0 || v.offer != offers[i] {
			return errAdmission
		}
	}
	v, err := p.call(ctx, "authorize", request{Match: id, Layout: layout, Players: ids[:], Offers: offers[:]}, "")
	if err != nil || !v.Authorized {
		return errors.New("admission declined")
	}
	return nil
}
