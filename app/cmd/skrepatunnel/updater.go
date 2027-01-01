package main

import (
	"bufio"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"time"
)

const (
	githubRepoOwner  = "perpointt"
	githubRepoName   = "SkrepaTunnel"
	maxUpdateBytes   = 250 * 1024 * 1024
)

var (
	githubReleasesAPIBase = "https://api.github.com"
	updaterHTTPClient     = &http.Client{Timeout: 12 * time.Second}
)

type ghRelease struct {
	TagName string    `json:"tag_name"`
	HTMLURL string    `json:"html_url"`
	Body    string    `json:"body"`
	Draft   bool      `json:"draft"`
	Assets  []ghAsset `json:"assets"`
}

type ghAsset struct {
	Name               string `json:"name"`
	BrowserDownloadURL string `json:"browser_download_url"`
}

func CheckForUpdates(currentVersion string) (*UpdateInfo, error) {
	url := fmt.Sprintf("%s/repos/%s/%s/releases/latest", strings.TrimRight(githubReleasesAPIBase, "/"), githubRepoOwner, githubRepoName)
	req, err := http.NewRequest(http.MethodGet, url, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("Accept", "application/vnd.github+json")
	req.Header.Set("User-Agent", "SkrepaTunnel/"+currentVersion)

	resp, err := updaterHTTPClient.Do(req)
	if err != nil {
		return nil, fmt.Errorf("не удалось связаться с GitHub: %w", err)
	}
	defer resp.Body.Close()

	if resp.StatusCode == http.StatusNotFound {
		return &UpdateInfo{
			CurrentVersion: normalizeSemver(currentVersion),
			LatestVersion:  normalizeSemver(currentVersion),
			HasUpdate:      false,
			CheckedAt:      time.Now(),
		}, nil
	}
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("GitHub API вернул HTTP %d", resp.StatusCode)
	}

	var rel ghRelease
	if err := json.NewDecoder(io.LimitReader(resp.Body, 2*1024*1024)).Decode(&rel); err != nil {
		return nil, fmt.Errorf("ошибка чтения ответа GitHub: %w", err)
	}

	latest := normalizeSemver(rel.TagName)
	cur := normalizeSemver(currentVersion)
	hasUpdate := compareSemver(latest, cur) > 0

	assetName, assetURL, checksumsURL := pickReleaseAsset(rel.Assets, runtime.GOOS, runtime.GOARCH)

	return &UpdateInfo{
		CurrentVersion: cur,
		LatestVersion:  latest,
		HasUpdate:      hasUpdate,
		ReleaseURL:     rel.HTMLURL,
		ReleaseNotes:   strings.TrimSpace(rel.Body),
		AssetName:      assetName,
		AssetURL:       assetURL,
		ChecksumsURL:   checksumsURL,
		CheckedAt:      time.Now(),
	}, nil
}

func pickReleaseAsset(assets []ghAsset, goos, goarch string) (name, url, checksumsURL string) {
	for _, a := range assets {
		if strings.EqualFold(a.Name, "SHA256SUMS.txt") {
			checksumsURL = a.BrowserDownloadURL
		}
	}

	var preferred []string
	switch goos {
	case "windows":
		preferred = []string{
			fmt.Sprintf("-windows-%s-setup.exe", goarch),
			"-windows-amd64-setup.exe",
		}
	case "darwin":
		preferred = []string{
			fmt.Sprintf("-macos-%s.zip", goarch),
			fmt.Sprintf("-macos-%s.dmg", goarch),
		}
	case "linux":
		preferred = []string{
			fmt.Sprintf("-linux-%s.deb", goarch),
			fmt.Sprintf("-linux-%s.tar.gz", goarch),
		}
	}

	for _, suf := range preferred {
		for _, a := range assets {
			if strings.HasSuffix(strings.ToLower(a.Name), strings.ToLower(suf)) {
				return a.Name, a.BrowserDownloadURL, checksumsURL
			}
		}
	}
	return "", "", checksumsURL
}

func normalizeSemver(v string) string {
	v = strings.TrimSpace(v)
	v = strings.TrimPrefix(v, "v")
	v = strings.TrimPrefix(v, "V")
	if idx := strings.IndexAny(v, "+-"); idx >= 0 {
		v = v[:idx]
	}
	return v
}

func parseSemverParts(v string) [3]int {
	var out [3]int
	parts := strings.Split(normalizeSemver(v), ".")
	for i := 0; i < len(parts) && i < 3; i++ {
		n, _ := strconv.Atoi(parts[i])
		out[i] = n
	}
	return out
}

// compareSemver returns 1 if a > b, -1 if a < b, 0 if equal.
func compareSemver(a, b string) int {
	pa := parseSemverParts(a)
	pb := parseSemverParts(b)
	for i := 0; i < 3; i++ {
		if pa[i] > pb[i] {
			return 1
		}
		if pa[i] < pb[i] {
			return -1
		}
	}
	return 0
}

func parseChecksumForFile(checksumsText, filename string) string {
	sc := bufio.NewScanner(strings.NewReader(checksumsText))
	for sc.Scan() {
		fields := strings.Fields(sc.Text())
		if len(fields) < 2 {
			continue
		}
		hash := strings.ToLower(strings.TrimSpace(fields[0]))
		name := strings.TrimPrefix(strings.TrimSpace(fields[1]), "*")
		if filepath.Base(name) == filepath.Base(filename) && len(hash) == 64 {
			return hash
		}
	}
	return ""
}

func DownloadAndInstallUpdate(info *UpdateInfo, paths AppPaths) (string, error) {
	if info == nil || !info.HasUpdate {
		return "", fmt.Errorf("Новых обновлений нет")
	}
	if info.AssetURL == "" || info.AssetName == "" {
		return "", fmt.Errorf("В релизе v%s не найден установщик для %s/%s", info.LatestVersion, runtime.GOOS, runtime.GOARCH)
	}

	tmpDir, err := os.MkdirTemp("", "skrepatunnel-update-*")
	if err != nil {
		return "", err
	}
	destPath := filepath.Join(tmpDir, filepath.Base(info.AssetName))

	client := &http.Client{Timeout: 5 * time.Minute}
	req, err := http.NewRequest(http.MethodGet, info.AssetURL, nil)
	if err != nil {
		return "", err
	}
	req.Header.Set("User-Agent", "SkrepaTunnel/"+AppVersion)

	resp, err := client.Do(req)
	if err != nil {
		return "", fmt.Errorf("ошибка скачивания обновления: %w", err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return "", fmt.Errorf("не удалось скачать файл обновления (HTTP %d)", resp.StatusCode)
	}

	outFile, err := os.OpenFile(destPath, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, 0o600)
	if err != nil {
		return "", err
	}
	hasher := sha256.New()
	written, copyErr := io.Copy(io.MultiWriter(outFile, hasher), io.LimitReader(resp.Body, maxUpdateBytes+1))
	closeErr := outFile.Close()
	if copyErr != nil {
		return "", fmt.Errorf("ошибка сохранения файла обновления: %w", copyErr)
	}
	if closeErr != nil {
		return "", closeErr
	}
	if written > maxUpdateBytes {
		_ = os.Remove(destPath)
		return "", fmt.Errorf("файл обновления превышает допустимый размер")
	}

	actualSHA := hex.EncodeToString(hasher.Sum(nil))

	// Verify SHA-256 against SHA256SUMS.txt from the same release
	if info.ChecksumsURL != "" {
		csReq, err := http.NewRequest(http.MethodGet, info.ChecksumsURL, nil)
		if err != nil {
			return "", err
		}
		csReq.Header.Set("User-Agent", "SkrepaTunnel/"+AppVersion)
		csResp, err := client.Do(csReq)
		if err != nil {
			_ = os.Remove(destPath)
			return "", fmt.Errorf("не удалось скачать SHA256SUMS.txt для проверки подлинности: %w", err)
		}
		csBody, _ := io.ReadAll(io.LimitReader(csResp.Body, 512*1024))
		csResp.Body.Close()
		if csResp.StatusCode != http.StatusOK {
			_ = os.Remove(destPath)
			return "", fmt.Errorf("ошибка скачивания SHA256SUMS.txt (HTTP %d)", csResp.StatusCode)
		}
		expectedSHA := parseChecksumForFile(string(csBody), info.AssetName)
		if expectedSHA == "" {
			_ = os.Remove(destPath)
			return "", fmt.Errorf("файл %s не найден в SHA256SUMS.txt", info.AssetName)
		}
		if expectedSHA != actualSHA {
			_ = os.Remove(destPath)
			return "", fmt.Errorf("не совпала контрольная сумма SHA-256 для %s", info.AssetName)
		}
	}

	return installDownloadedUpdate(destPath, paths)
}
