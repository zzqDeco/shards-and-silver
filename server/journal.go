package main

import (
	"bytes"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"syscall"
)

// Only the live manifest uses pages. Portable backups always contain the
// full journal and require no knowledge of the original season directory.
const pageSize = 1024

func pagePath(path string, digest [32]byte) string {
	return filepath.Join(filepath.Dir(path), fmt.Sprintf("journal-%x.json", digest))
}

func readPage(name string) ([]byte, error) {
	f, err := os.OpenFile(name, os.O_RDONLY|syscall.O_NOFOLLOW|syscall.O_NONBLOCK, 0)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	info, err := f.Stat()
	if err != nil {
		return nil, err
	}
	if !info.Mode().IsRegular() {
		return nil, errDamaged
	}
	return io.ReadAll(f)
}

// A crash between publishing a page and publishing the manifest can leave
// an orphan. Reuse identical bytes only, and complete the directory sync.
func publishPage(path string, b []byte, syncDir func(*os.File) error) error {
	published, err := writeState(path, b, false, syncDir)
	if published || !errors.Is(err, os.ErrExist) {
		return err
	}
	past, err := readPage(path)
	if err != nil {
		return err
	}
	if !bytes.Equal(past, b) {
		return errDamaged
	}
	dir, err := os.Open(filepath.Dir(path))
	if err != nil {
		return err
	}
	defer dir.Close()
	return syncDir(dir)
}

func (s *season) sealPages(path string, syncDir func(*os.File) error) error {
	if s.Ledger == nil || len(s.Ledger.Journal) < pageSize {
		return nil
	}
	// The candidate can share its Ledger with the live state (allocate).
	// Mutate only its own slice headers before the manifest commit.
	v := *s.Ledger
	s.Ledger = &v
	s.Pages = s.Pages[:len(s.Pages):len(s.Pages)]
	for len(v.Journal) >= pageSize {
		b, err := json.Marshal(v.Journal[:pageSize])
		if err != nil {
			return err
		}
		hash := sha256.Sum256(b)
		if err := publishPage(pagePath(path, hash), b, syncDir); err != nil {
			return err
		}
		s.Pages = append(s.Pages, hash)
		v.Journal = v.Journal[pageSize:]
	}
	// Release even a large imported v3 journal after its first commit.
	v.Journal = append([]posting(nil), v.Journal...)
	return nil
}

func (s *season) expandPages(path string) error {
	if path == "" || s.Ledger == nil || len(s.Ledger.Journal) >= pageSize {
		return errDamaged
	}
	var all []posting
	for _, digest := range s.Pages {
		b, err := readPage(pagePath(path, digest))
		if err != nil {
			return err
		}
		var page []posting
		if sha256.Sum256(b) != digest || json.Unmarshal(b, &page) != nil || len(page) != pageSize {
			return errDamaged
		}
		all = append(all, page...)
	}
	s.Ledger.Journal = append(all, s.Ledger.Journal...)
	s.Pages = nil
	return nil
}
