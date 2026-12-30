package main

import (
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"
)

// UpdateAllRuleSets downloads all 21 .srs rule-sets concurrently with atomic replacement.
func UpdateAllRuleSets(destDir string) (updated int, errs []string) {
	if err := os.MkdirAll(destDir, 0o755); err != nil {
		return 0, []string{err.Error()}
	}

	client := &http.Client{Timeout: 25 * time.Second}
	var mu sync.Mutex
	var wg sync.WaitGroup
	sem := make(chan struct{}, 5)

	for _, rs := range RuleSetCatalog {
		rs := rs
		wg.Add(1)
		go func() {
			defer wg.Done()
			sem <- struct{}{}
			defer func() { <-sem }()

			err := downloadRuleSet(client, rs.URL, filepath.Join(destDir, rs.ID+".srs"))
			mu.Lock()
			defer mu.Unlock()
			if err != nil {
				errs = append(errs, fmt.Sprintf("%s: %v", rs.ID, err))
			} else {
				updated++
			}
		}()
	}
	wg.Wait()
	return updated, errs
}

func downloadRuleSet(client *http.Client, rawURL, dst string) error {
	req, err := http.NewRequest(http.MethodGet, rawURL, nil)
	if err != nil {
		return err
	}
	req.Header.Set("User-Agent", "SkrepaTunnel/1.0")
	resp, err := client.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return fmt.Errorf("HTTP %d", resp.StatusCode)
	}

	tmp := dst + ".tmp"
	f, err := os.OpenFile(tmp, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, 0o644)
	if err != nil {
		return err
	}
	// Verify sing-box binary rule-set magic header ("SRS") before replacing working file
	var magic [3]byte
	if _, err := io.ReadFull(resp.Body, magic[:]); err != nil {
		_ = f.Close()
		_ = os.Remove(tmp)
		return fmt.Errorf("некорректный ответ (файл слишком короткий)")
	}
	if string(magic[:]) != "SRS" {
		_ = f.Close()
		_ = os.Remove(tmp)
		return fmt.Errorf("неверный формат .srs (возможна заглушка провайдера)")
	}
	if _, err := f.Write(magic[:]); err != nil {
		_ = f.Close()
		_ = os.Remove(tmp)
		return err
	}
	n, err := io.Copy(f, resp.Body)
	closeErr := f.Close()
	if err != nil || closeErr != nil || n == 0 {
		_ = os.Remove(tmp)
		if err != nil {
			return err
		}
		if closeErr != nil {
			return closeErr
		}
		return fmt.Errorf("пустой файл")
	}
	if err := os.Rename(tmp, dst); err != nil {
		_ = os.Remove(tmp)
		return err
	}
	return nil
}

func formatRuleSetUpdateError(updated int, errs []string) string {
	if len(errs) == 0 {
		return ""
	}
	if len(errs) > 3 {
		return fmt.Sprintf("обновлено %d/%d (%s и ещё %d)", updated, len(RuleSetCatalog), strings.Join(errs[:3], "; "), len(errs)-3)
	}
	return fmt.Sprintf("обновлено %d/%d (%s)", updated, len(RuleSetCatalog), strings.Join(errs, "; "))
}
