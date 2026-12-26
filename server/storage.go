package main

import (
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"sync"
)

type snapshotFile struct {
	Version int
	Data    json.RawMessage
	Digest  [32]byte
}

func encodeSeason(state season) ([]byte, error) {
	b, err := json.Marshal(state)
	if err != nil {
		return nil, err
	}
	version := 3
	if len(state.Pages) != 0 {
		version = 4
	}
	return json.Marshal(snapshotFile{version, b, sha256.Sum256(b)})
}

var errDamaged = errors.New("inconsistent standings or ledger")

func decodeSeason(b []byte) (season, error) {
	return decodeSnapshot(b, "", false)
}

func decodeSnapshot(b []byte, path string, portable bool) (season, error) {
	var state season
	var file snapshotFile
	if err := json.Unmarshal(b, &file); err != nil {
		return state, err
	}
	if file.Version != 0 {
		if file.Version < 1 || file.Version > 4 || sha256.Sum256(file.Data) != file.Digest {
			return state, errDamaged
		}
		b = file.Data
	}
	if err := json.Unmarshal(b, &state); err != nil {
		return state, err
	}
	// v1 and the original ratings-only snapshots only had three seats.
	// Mark the historical IDs once. Never infer a legacy game from a
	// missing name on a new receipt or create a fourth refund for it.
	if file.Version < 2 {
		state.LegacyThrough = state.Next
	}
	if state.LegacyThrough > state.Next || state.Ratings == nil || state.Receipts == nil {
		return state, errDamaged
	}
	for id, entry := range state.Receipts {
		if id == 0 || id > state.Next {
			return state, errDamaged
		}
		if id <= state.LegacyThrough && (entry.Result.Players[3] != "" || entry.Result.Scores[3] != 0) {
			return state, errDamaged
		}
		for i, name := range entry.Result.Players {
			if i == 3 && id <= state.LegacyThrough {
				continue
			}
			if name == "" {
				return state, errDamaged
			}
			if _, ok := state.Ratings[name]; !ok {
				return state, errDamaged
			}
		}
	}
	if (file.Version == 4) != (len(state.Pages) > 0) {
		return state, errDamaged
	}
	// Check the complete history at startup and backup. During play keep
	// only the manifest and the active tail in memory.
	pages := state.Pages
	var tail []posting
	if len(pages) > 0 {
		if state.Ledger == nil {
			return state, errDamaged
		}
		tail = state.Ledger.Journal
		if err := state.expandPages(path); err != nil {
			return state, err
		}
	}
	// Only legacy ratings-only files had no version or checksum.
	if v := state.Ledger; v != nil && (file.Version == 0 || !v.consistent(state)) {
		return state, errDamaged
	}
	if !portable && len(pages) > 0 {
		state.Pages = pages
		state.Ledger.Journal = tail
	}
	return state, nil
}

func (v *ledger) consistent(state season) bool {
	if v.Players == nil || v.Admissions == nil {
		return false
	}
	balances := map[string]int64{}
	claims := map[string]uint64{}
	names := map[string]bool{}
	devices := map[[32]byte]bool{}
	type payment struct {
		id    string
		match uint64
	}
	holds, refunds := map[payment]int64{}, map[payment]int64{}
	awards := map[payment]int64{}
	for _, e := range v.Journal {
		if _, ok := v.Players[e.Account]; !ok {
			return false
		}
		key := payment{e.Account, e.Reference}
		switch e.Kind {
		case "welcome":
			if _, exists := balances[e.Account]; exists || e.Change < 0 {
				return false
			}
		case "daily":
			if e.Change <= 0 || e.Reference <= claims[e.Account] {
				return false
			}
			claims[e.Account] = e.Reference
		case "hold":
			if e.Change >= 0 || holds[key] != 0 {
				return false
			}
			holds[key] = -e.Change
		case "prize":
			if e.Change <= 0 || holds[key] == 0 || awards[key] != 0 {
				return false
			}
			awards[key] = e.Change
		case "refund":
			if e.Change <= 0 || holds[key] != e.Change || refunds[key] != 0 {
				return false
			}
			refunds[key] = e.Change
		default:
			return false
		}
		balances[e.Account] += e.Change
		if balances[e.Account] < 0 {
			return false
		}
	}
	for id, w := range v.Players {
		balance, ok := balances[id]
		if !ok || w.ID != id || id == "" || names[w.Name] || balance != w.Balance || claims[id] != w.Claimed {
			return false
		}
		names[w.Name] = true
		if len(w.Devices) > maxDevices {
			return false
		}
		for _, device := range w.Devices {
			if device.Until <= 0 || device.Digest == [32]byte{} || devices[device.Digest] {
				return false
			}
			devices[device.Digest] = true
		}
	}
	for id, h := range v.Admissions {
		r, finished := state.Receipts[id]
		if !rankedTable(h.Layout) || id == 0 || id > state.Next || h.Price <= 0 || (finished && r.Result.Players != h.Players) {
			return false
		}
		switch h.Status {
		case "held", "refunded":
			if finished {
				return false
			}
		case "distributed":
			if isRiichi(h.Layout) {
				if !validEastPoints(r.Points, r.Forfeits) || r.Result.Scores != eastOrder(r.Points) {
					return false
				}
			} else if r.Points != [seats]int32{} {
				return false
			}
			if !finished || id <= state.LegacyThrough || h.Price > 1_000_000 || r.Forfeits >= (1<<seats)-1 || r.Awards != prizes(id, h.Price, r.Result.Scores, r.Forfeits) {
				return false
			}
		case "spent":
			if !finished {
				return false
			}
		default:
			return false
		}
		if h.Status != "distributed" && (r.Forfeits != 0 || r.Awards != [seats]int64{}) {
			return false
		}
		if id <= state.LegacyThrough && (h.Players[3] != "" || h.Offers[3] != 0) {
			return false
		}
		for i, who := range h.Players {
			if i == 3 && id <= state.LegacyThrough {
				continue
			}
			key := payment{who, id}
			if awards[key] != r.Awards[i] || holds[key] != h.Price || (h.Status == "refunded") != (refunds[key] == h.Price) {
				return false
			}
			delete(holds, key)
			delete(refunds, key)
			delete(awards, key)
		}
	}
	for id := range state.Receipts {
		if _, ok := v.Admissions[id]; !ok {
			return false
		}
	}
	return len(holds) == 0 && len(refunds) == 0 && len(awards) == 0
}

var (
	pendingMu     sync.Mutex
	activePending = map[string]struct{}{}
)

func cleanPending(dir string) {
	dir = filepath.Clean(dir)
	pendingMu.Lock()
	defer pendingMu.Unlock()
	entries, err := os.ReadDir(dir)
	if err != nil {
		return
	}
	for _, e := range entries {
		if !strings.HasPrefix(e.Name(), ".pending-") || !e.Type().IsRegular() {
			continue
		}
		full := filepath.Join(dir, e.Name())
		if _, busy := activePending[full]; busy {
			continue
		}
		_ = os.Remove(full)
	}
}

func loadStandings(path string) (*standings, error) {
	s := &standings{path: path}
	b, err := readPage(path)
	if errors.Is(err, os.ErrNotExist) {
		cleanPending(filepath.Dir(path))
		s.Ratings = map[string]rating{}
		s.Receipts = map[uint64]receipt{}
		return s, nil
	}
	if err != nil {
		return nil, err
	}
	s.season, err = decodeSnapshot(b, path, false)
	if err == nil {
		cleanPending(filepath.Dir(path))
	}
	return s, err
}

// The private season directory has one writer. Publish the file and sync
// its parent before acknowledging. Stop admissions on ambiguous disk errors.
func writeState(path string, data []byte, replace bool, syncDir func(*os.File) error) (published bool, err error) {
	dir, err := os.Open(filepath.Dir(path))
	if err != nil {
		return false, err
	}
	defer dir.Close()
	dirPath := filepath.Clean(dir.Name())
	pendingMu.Lock()
	f, err := os.CreateTemp(dirPath, ".pending-*")
	if err == nil {
		activePending[f.Name()] = struct{}{}
	}
	pendingMu.Unlock()
	if err != nil {
		return false, err
	}
	defer func() {
		os.Remove(f.Name())
		pendingMu.Lock()
		delete(activePending, f.Name())
		pendingMu.Unlock()
	}()
	if _, err = f.Write(data); err == nil {
		err = f.Sync()
	}
	closeErr := f.Close()
	if err != nil {
		return false, err
	}
	if closeErr != nil {
		return false, closeErr
	}
	if replace {
		err = os.Rename(f.Name(), path)
	} else {
		err = os.Link(f.Name(), path)
	}
	if err != nil {
		return false, err
	}
	return true, syncDir(dir)
}

func (s *standings) commit(next season) (bool, error) {
	return s.commitWithSync(next, s.dirSync())
}

func (s *standings) commitWithSync(next season, syncDir func(*os.File) error) (published bool, err error) {
	if s.failed != nil {
		return false, s.failed
	}
	if err = next.sealPages(s.path, syncDir); err != nil {
		s.setFailed(err)
		return false, err
	}
	b, err := encodeSeason(next)
	if err == nil {
		published, err = writeState(s.path, b, true, syncDir)
		if published {
			// Rename has already changed the visible inode. A directory
			// sync failure makes durability uncertain, not visibility.
			s.season = next
		}
	}
	if err != nil {
		s.setFailed(err)
	}
	return published, err
}

// Snapshot and restore never replace an existing destination. An online
// backup follows exactly one immutable manifest, even during a page rollover.
func copyState(src, dst string, backup bool) error {
	b, err := os.ReadFile(src)
	if err != nil {
		return err
	}
	var state season
	if backup {
		state, err = decodeSnapshot(b, src, true)
		if err == nil {
			b, err = encodeSeason(state)
		}
	} else {
		state, err = decodeSeason(b)
	}
	if err != nil {
		return err
	}
	if state.Ledger == nil {
		return errDamaged
	}
	if _, err = writeState(dst, b, false, (*os.File).Sync); err != nil {
		return err
	}
	copy, err := os.ReadFile(dst)
	if err != nil || sha256.Sum256(copy) != sha256.Sum256(b) {
		return errors.New("snapshot verification failed")
	}
	return nil
}

func stateTask(dir, op, file string) error {
	if !filepath.IsAbs(dir) {
		return errors.New("private directory required")
	}
	target := filepath.Join(dir, "standings.json")
	switch op {
	case "init":
		b, err := encodeSeason(season{Ledger: newLedger(), Ratings: map[string]rating{}, Receipts: map[uint64]receipt{}})
		if err != nil {
			return err
		}
		_, err = writeState(target, b, false, (*os.File).Sync)
		return err
	case "backup", "restore":
		if !filepath.IsAbs(file) {
			return errors.New("absolute snapshot path required")
		}
		if op == "backup" {
			return copyState(target, file, true)
		}
		return copyState(file, target, false)
	default:
		return fmt.Errorf("unknown state action %q", op)
	}
}
