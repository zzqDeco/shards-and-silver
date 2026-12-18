package main

import (
	"bytes"
	"context"
	"net/http/httptest"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/coder/websocket"
)

// Decode the wire format consumed by src/riichi.zig, independently of the
// table's encoder. No test player gets to inspect the referee's hand or wall.
type eastTable struct {
	*arena
	keys     [seats]byte
	clients  [seats]*websocket.Conn
	views    [seats][]byte
	receipts [seats][]byte
	calls    int
}

func (g *eastTable) next(i int, serial uint32) []byte {
	g.Helper()
	ctx, cancel := context.WithTimeout(g.ctx, 8*time.Second) // includes a 3s hand recap
	defer cancel()
	for {
		kind, b, err := g.clients[i].Read(ctx)
		if err != nil || kind != websocket.MessageBinary {
			g.Fatalf("seat %d waiting for serial %d: %v", i+1, serial, err)
		}
		switch {
		case len(b) == 2 && b[0] == 'P':
			continue // a pause or resume notification
		case len(b) == 18 && b[0] == 'T':
			if g.receipts[i] != nil {
				g.Fatal("duplicate settlement")
			}
			g.receipts[i] = b
			continue
		case len(b) != 512 || string(b[:3]) != "MJ\x01" || b[3] != g.keys[i] || b[20] != byte(i+1):
			g.Fatalf("map %d seat %d: unexpected packet (%d bytes)", g.keys[i], i+1, len(b))
		}
		seq := le.Uint32(b[4:])
		if seq+1 == serial || (b[8] != 'e' && le.Uint16(b[24:]) > 0) {
			continue // prior replies and the recap use the same serial
		}
		if seq != serial || b[9] >= seats || b[10] >= seats || b[11] >= 4 {
			g.Fatalf("seat %d expected serial %d, got %d; actor/dealer/hand %v", i+1, serial, seq, b[9:12])
		}
		return b
	}
}

func (g *eastTable) receive(serial uint32) {
	g.Helper()
	var copies [34]int
	for i := range g.clients {
		b := g.next(i, serial)
		g.views[i] = b
		public := g.views[0]
		if !bytes.Equal(b[8:16], public[8:16]) || !bytes.Equal(b[21:23], public[21:23]) || !bytes.Equal(b[32:84], public[32:84]) ||
			!bytes.Equal(b[98:288], public[98:288]) {
			g.Fatal("different public tables", serial, i)
		}
		onTurn := b[8] == 'd' && b[9] == byte(i)
		n := int(b[72+i])
		if n > 14 || (!onTurn && b[16] != 255) || b[8] == 'd' && onTurn != (b[288] != 0) || b[8] == 'e' && b[288] != 0 {
			g.Fatal("incorrect draw or options", serial, i)
		}
		for j, tile := range b[84:98] {
			if j >= n && tile != 255 || j < n && tile >= 34 {
				g.Fatal("concealed tile count", serial, i)
			}
			if j < n {
				copies[tile]++
				if copies[tile] > 4 {
					g.Fatal("impossible private hands", serial, tile)
				}
			}
		}
		if serial == 1 {
			if b[8] != 'd' || b[9] != b[10] || b[11] != 0 || le.Uint32(b[32+4*i:]) != 25000 ||
				onTurn && (n != 14 || b[16] != b[97]) || !onTurn && n != 13 {
				g.Fatal("bad opening deal", i)
			}
		}
	}
}

// Choose only actions offered on this socket. Send all simultaneous
// responses before waiting for the next public serial.
func (g *eastTable) play() {
	g.Helper()
	actions := 0
	for i, b := range g.views {
		if b[288] == 0 {
			continue
		}
		move := make([]byte, moveBytes)
		move[0], move[4], move[8] = byte(i+1), g.keys[i], 'J'
		copy(move[12:16], b[4:8])
		// Take a legal win, call or declaration in preference to a discard.
		const priority = "twpckardx"
		best := len(priority)
		for j := 288; j < 384 && b[j] != 0; j += 2 {
			kind, tile := b[j], b[j+1]
			order := strings.IndexByte(priority, kind)
			if order < 0 || tile >= 34 && tile != 255 {
				g.Fatal("invalid legal action", kind, tile)
			}
			if (kind == 'd' || kind == 'r') && (tile >= 34 || bytes.IndexByte(b[84:98], tile) < 0) {
				g.Fatal("discard outside the seat's hand")
			}
			if order < best {
				best, move[16], move[17] = order, kind, tile
			}
		}
		if b[8] == 'r' && move[16] != 'x' {
			g.calls++
		}
		g.send(g.clients[i], move)
		// A repeated first command must not skip the reaction window or
		// the next seat's draw. receive checks each unit serial advance.
		if le.Uint32(b[4:]) == 1 {
			g.send(g.clients[i], move)
		}
		actions++
	}
	if actions == 0 {
		g.Fatal("no legal responses")
	}
}

func TestEastCutoff(t *testing.T) {
	now := time.Now()
	table := dealTiles(2, now)
	g := table.Game
	serial := g.Serial
	var peers [seats]*player
	for i := range peers {
		peers[i] = &player{}
	}
	absent := (g.Actor + 1) % seats
	peers[absent] = nil
	var missing [seats]time.Time
	missing[absent] = now
	table.advance(peers, missing, now.Add(6*time.Second))
	if g.Serial != serial {
		t.Fatal("an unrelated absence shortened the active turn")
	}
	i := g.Actor
	peers[i] = nil
	missing[i] = now.Add(6 * time.Second)
	table.advance(peers, missing, now.Add(11*time.Second-time.Nanosecond))
	if g.Serial != serial {
		t.Fatal("skipped before five seconds")
	}
	table.advance(peers, missing, now.Add(11*time.Second))
	if g.Serial != serial+1 {
		t.Fatal("missing turn did not advance exactly once")
	}
	table.Completed = [seats]int32{-1000, 27000, 31000, 42000}
	g.LastResult.Kind, g.LastResult.Winners, g.LastResult.Delta[0] = 't', 1, 2000
	b := table.Packet(0, true, now)
	if b[8] != 'e' || b[21] != 0 || b[22] != 0 || le.Uint32(b[48:]) != 0 || int32(le.Uint32(b[32:])) != -1000 {
		t.Fatal("cutoff leaked a previous win or in-progress scores")
	}
	if validEastPoints(table.Completed, 0) || !validEastPoints(table.Completed, 1<<i) {
		t.Fatal("unclaimed riichi stake is only allowed on cutoff")
	}
	if validEastPoints([seats]int32{20001, 19999, 30000, 30000}, 0) {
		t.Fatal("points must be multiples of 100")
	}
}

func TestCasualLastSeatAtCapacity(t *testing.T) {
	s := isolated(t, "")
	for key := range byte(tableCount) {
		if tableInfo(key).matchKey != key || !casualTable(key) {
			continue
		}
		var waiting []*websocket.Conn
		for i := range seats - 1 {
			waiting = append(waiting, s.open(i, 'S', key, 0))
			for _, c := range waiting {
				if !bytes.Equal(s.read(c), []byte{'W', byte(i + 1)}) {
					t.Fatal("bad queue count", key, i)
				}
			}
		}
	}
	if !bytes.Equal(s.read(s.open(3, 'S', 2, 0)), []byte{'S', 4}) {
		t.Fatal("all queues stuck at three seats")
	}
}

func TestEastCasualTables(t *testing.T) {
	s := isolated(t, "")
	// Both wire keys occupy the same four places. Exercise each key as
	// the last arrival, plus complete tables of unmodified clients.
	for _, keys := range [][seats]byte{{2, 3, 2, 3}, {3, 2, 3, 2}, {2, 2, 2, 2}, {3, 3, 3, 3}} {
		g := &eastTable{arena: s, keys: keys}
		for i, key := range keys {
			g.clients[i] = s.open(i, 'S', key, 0)
			if i < seats-1 {
				for _, c := range g.clients[:i+1] {
					if b := s.read(c); !bytes.Equal(b, []byte{'W', byte(i + 1)}) {
						t.Fatalf("Riichi players split across queues for %v: %v", keys, b)
					}
				}
			}
		}
		for i, c := range g.clients {
			if b := s.read(c); !bytes.Equal(b, []byte{'S', byte(i + 1)}) {
				t.Fatal("casual seat", i+1, b)
			}
		}
		g.receive(1)
		g.play()
		g.receive(2)
		g.clients[0].CloseNow()
		ctx, cancel := context.WithTimeout(s.ctx, 4*time.Second)
		for _, c := range g.clients[1:] {
			for {
				_, b, err := c.Read(ctx)
				if websocket.CloseStatus(err) == websocket.StatusNormalClosure {
					break
				}
				// A timer update for the current hand may be in flight.
				if err != nil || len(b) != 512 || le.Uint32(b[4:]) != 2 {
					cancel()
					t.Fatal("casual table did not close", err)
				}
			}
		}
		cancel()
	}
	if s.a.admissions != 0 || s.l.book.Next != 0 {
		t.Fatal("casual game entered the league")
	}
}

func TestRankedCannotPickTable(t *testing.T) {
	s := isolated(t, "")
	for key := byte(0); key < tableCount; key++ {
		c := s.open(0, 'R', key, 51)
		if b := s.read(c); !bytes.Equal(b, []byte{'X'}) {
			t.Fatalf("ranked accepted client map %d", key)
		}
		c.CloseNow()
	}
}

func TestRankedEastMatch(t *testing.T) {
	a := testHouse(t, demoRules)
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	s := &arena{T: t, ctx: ctx, l: newLeague(ctx, a, a.book, "")}
	s.l.tick = 5 * time.Millisecond
	mux := tableRoutes(ctx, &floor{}, s.l)
	server := httptest.NewServer(mux)
	t.Cleanup(func() { cancel(); server.Close(); mux.sockets.Wait(); s.l.wait() })
	var ids [seats]string
	for i, name := range []string{"east", "south", "west", "north"} {
		id, user := fixtureUser(t, a, name)
		ids[i] = id
		s.urls[i] = strings.Replace(server.URL, "http:", "ws:", 1) + playPath
		s.sessions[i] = user.Session
		c := s.open(i, 'P', randomTable, 0)
		profile := s.read(c)
		c.CloseNow()
		if len(profile) != accountBytes || profile[0] != 'A' || profile[1]&2 == 0 || le.Uint64(profile[10:]) == 0 {
			t.Fatal("ranked entry missing")
		}
		s.offers[i] = le.Uint64(profile[10:])
	}
	const key byte = 3
	clients, id := s.seat(key)
	g := eastTable{arena: s, keys: [seats]byte{key, key, key, key}, clients: clients}
	g.receive(1)
	// Disconnect the dealer before the first discard. Only the original
	// table key can reclaim the same private hand and action list.
	actor := int(g.views[0][9])
	g.clients[actor].CloseNow()
	s.waitMissing(actor)
	if b := s.read(s.open(actor, 'U', 2, id)); !bytes.Equal(b, []byte{'X'}) {
		t.Fatal("resume accepted a different court")
	}
	g.clients[actor] = s.open(actor, 'U', key, id)
	welcome := s.until(g.clients[actor], 'S')
	if len(welcome) != 11 || welcome[1] != byte(actor+1) || le.Uint64(welcome[2:]) != id || welcome[10] != key {
		t.Fatal("resume changed seat, table or match")
	}
	if b := g.next(actor, 1); !bytes.Equal(b[:18], g.views[actor][:18]) || !bytes.Equal(b[20:], g.views[actor][20:]) {
		t.Fatal("reconnect changed the deal")
	}
	balances(t, a.book, ids, [seats]int64{5, 5, 5, 5})
	for serial := uint32(2); g.views[0][8] != 'e'; serial++ {
		g.play()
		g.receive(serial)
	}
	var points [seats]int32
	var total int32
	for i := range points {
		points[i] = int32(le.Uint32(g.views[0][32+i*4:]))
		total += points[i]
	}
	if total != 100000 || g.views[0][11] != 3 {
		t.Fatal("incomplete East match", points)
	}
	var scores [seats]uint32
	for i, p := range points {
		for _, q := range points {
			if p > q {
				scores[i]++
			}
		}
	}
	s.l.book.mu.Lock()
	entry := s.l.book.Receipts[id]
	s.l.book.mu.Unlock()
	if entry.Points != points || entry.Result.Players != ids || entry.Result.Scores != scores || entry.Forfeits != 0 {
		t.Fatal("receipt did not match the completed hands", points, scores)
	}
	awards := prizes(id, demoRules.Entry, scores, 0)
	var want [seats]int64
	for i, msg := range g.receipts {
		want[i] = demoRules.Initial - demoRules.Entry + awards[i]
		if msg == nil || msg[13] != 0 || le.Uint32(msg[14:]) != uint32(awards[i]) ||
			le.Uint32(msg[9:]) != entry.After[i].Played || (entry.After[i].Played == 0) != allTied(scores) {
			t.Fatal("wrong receipt for seat", i+1)
		}
	}
	// Fetch the signed-in dealer's own receipt once more without a new admission.
	g.clients[actor].Close(websocket.StatusNormalClosure, "done")
	until := time.Now().Add(4 * time.Second)
	for {
		c := s.open(actor, 'U', key, id)
		msg := s.read(c)
		if bytes.Equal(msg, []byte{'U'}) && time.Now().Before(until) {
			c.CloseNow()
			time.Sleep(time.Millisecond)
			continue
		}
		if !bytes.Equal(msg, welcome) || !bytes.Equal(s.read(c), g.receipts[actor]) || !bytes.Equal(s.read(c), g.views[actor]) {
			t.Fatal("different receipt or private final table on rejoin")
		}
		break
	}
	balances(t, a.book, ids, want)
	// Backup and restore use separate disposable directories. Replaying
	// the durable result must not charge, credit or rate anybody twice.
	file, dir := filepath.Join(t.TempDir(), "east.snapshot"), t.TempDir()
	if err := stateTask(filepath.Dir(a.book.path), "backup", file); err != nil {
		t.Fatal(err)
	}
	if err := stateTask(dir, "restore", file); err != nil {
		t.Fatal(err)
	}
	restored := reopen(t, dir, a.rules).book
	slot := restored.Ledger.Admissions[id]
	if len(restored.Receipts) != 1 || restored.Receipts[id] != entry || slot.Layout != key || slot.Status != "distributed" {
		t.Fatal("lost East hand result, map or admission on restore")
	}
	if again, err := restored.settleEast(id, ids, points, 0); err != nil || again != entry {
		t.Fatal("restored settlement lost idempotence", err)
	}
	for i, who := range ids {
		if restored.lookup(who) != entry.After[i] {
			t.Fatal("restored rating mismatch", i)
		}
	}
	balances(t, restored, ids, want)
	t.Logf("East match serial %d, points %v, tokens %v, calls %d", le.Uint32(g.views[0][4:]), points, want, g.calls)
}

func TestCasualRiichiAutoReleaseAndBandwidth(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	f := &floor{}
	mux := tableRoutes(ctx, f, nil)
	server := httptest.NewServer(mux)
	defer func() {
		cancel()
		server.Close()
		mux.sockets.Wait()
	}()
	wsURL := strings.Replace(server.URL, "http:", "ws:", 1) + playPath
	dialCasual := func(key byte) *websocket.Conn {
		t.Helper()
		c, _, err := websocket.Dial(ctx, wsURL, nil)
		if err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { c.CloseNow() })
		if err := c.Write(ctx, websocket.MessageBinary, []byte{'S', 'S', protocolVersion, key}); err != nil {
			t.Fatal(err)
		}
		return c
	}
	readUntilSeat := func(c *websocket.Conn, want byte) {
		t.Helper()
		for {
			_, b, err := c.Read(ctx)
			if err != nil {
				t.Fatal(err)
			}
			if b[0] == 'W' {
				continue
			}
			if !bytes.Equal(b, []byte{'S', want}) {
				t.Fatalf("got %v, want S %d", b, want)
			}
			return
		}
	}

	var c [seats]*websocket.Conn
	for i := range c {
		c[i] = dialCasual(2)
	}
	for i := range c {
		readUntilSeat(c[i], byte(i+1))
		// Drain initial MJ1 frame.
		_, b, err := c[i].Read(ctx)
		if err != nil || len(b) != 512 || string(b[:3]) != "MJ\x01" {
			t.Fatalf("seat %d bad opening deal: %v", i+1, err)
		}
	}

	// Casual Riichi seat 1 must NOT receive the 13x Crest-host bandwidth multiplier.
	f.mu.Lock()
	if !f.table[0].riichi {
		f.mu.Unlock()
		t.Fatal("casual Riichi seat 1 missing riichi flag")
	}
	if f.table[0].spend((seats-1)*snapshotBytes, time.Now()) {
		f.mu.Unlock()
		t.Fatal("casual Riichi seat 1 received Crest-host snapshot bandwidth")
	}
	// Reset credit so seat 1 can still send a normal 44-byte Riichi move.
	f.table[0].credit = 0
	f.table[0].updated = time.Now().Add(-time.Second)

	// Fast-forward the active casual game to East 4's final discard.
	actor, tile := advanceGameToFinalDiscard(t, f.tiles.Game)
	for i, score := range f.tiles.Game.Scores {
		f.tiles.Completed[i] = int32(score)
	}
	move := make([]byte, moveBytes)
	move[0], move[4], move[8], move[16], move[17] = byte(actor+1), 2, 'J', 'd', tile
	le.PutUint32(move[12:], f.tiles.Game.Serial)
	f.mu.Unlock()

	if err := c[actor].Write(ctx, websocket.MessageBinary, move); err != nil {
		t.Fatal(err)
	}
	// All four seats receive the final MJ1 ('e') frame followed by normal closure.
	for i := range c {
		gotFinal := false
		for {
			_, b, err := c[i].Read(ctx)
			if websocket.CloseStatus(err) == websocket.StatusNormalClosure {
				break
			}
			if err != nil {
				t.Fatalf("seat %d unexpected close before normal closure: %v", i+1, err)
			}
			if len(b) == 512 && string(b[:3]) == "MJ\x01" && b[8] == 'e' {
				gotFinal = true
			}
		}
		if !gotFinal {
			t.Fatalf("seat %d did not receive final MJ1 frame before close", i+1)
		}
	}

	// The sole casual table is already released: a new table on court 3 can start immediately.
	var next [seats]*websocket.Conn
	for i := range next {
		next[i] = dialCasual(3)
	}
	for i := range next {
		readUntilSeat(next[i], byte(i+1))
	}
}
