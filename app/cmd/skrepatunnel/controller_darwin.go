//go:build darwin

package main

import (
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"os/user"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"time"
)

const (
	macHelperPath          = "/usr/local/libexec/skrepa-ctl"
	macInstalledSingbox    = "/usr/local/libexec/skrepa-singbox"
	macInstalledBuilder    = "/usr/local/libexec/skrepa-builder"
	macRequiredHelperVer   = 3
	macSystemLogFile       = "/var/log/skrepatunnel-singbox.log"
)

type macCtlStatusJSON struct {
	VpnRunning        bool   `json:"vpn_running"`
	PID               int    `json:"pid"`
	KillSwitchEnabled bool   `json:"killswitch_enabled"`
	PfAnchorLoaded    bool   `json:"pf_anchor_loaded"`
	ClashApiUp        bool   `json:"clash_api_up"`
	ActiveInterface   string `json:"active_interface"`
	NetworkService    string `json:"network_service"`
	DirectDNS         string `json:"direct_dns"`
}

type SystemController struct {
	paths         AppPaths
	mu            sync.Mutex
	cachedHelper  bool
	helperMtime   time.Time
	helperChecked time.Time
}

func NewSystemController(paths AppPaths) *SystemController {
	return &SystemController{paths: paths}
}

func (c *SystemController) isHelperInstalled() bool {
	c.mu.Lock()
	defer c.mu.Unlock()

	if !c.helperChecked.IsZero() && time.Since(c.helperChecked) < 3*time.Second {
		return c.cachedHelper
	}
	c.helperChecked = time.Now()

	for _, p := range []string{macHelperPath, macInstalledSingbox, macInstalledBuilder} {
		info, err := os.Stat(p)
		if err != nil || info.IsDir() || info.Mode()&0o111 == 0 {
			c.cachedHelper = false
			c.helperMtime = time.Time{}
			return false
		}
	}

	info, err := os.Stat(macHelperPath)
	if err != nil {
		c.cachedHelper = false
		return false
	}
	if !c.helperMtime.IsZero() && info.ModTime().Equal(c.helperMtime) && c.cachedHelper {
		return true
	}

	raw, err := os.ReadFile(macHelperPath)
	if err != nil || !strings.Contains(string(raw), fmt.Sprintf("SKREPA_HELPER_VERSION=%d", macRequiredHelperVer)) {
		c.cachedHelper = false
		c.helperMtime = time.Time{}
		return false
	}

	c.helperMtime = info.ModTime()
	c.cachedHelper = true
	return true
}

func (c *SystemController) invalidateHelperCache() {
	c.mu.Lock()
	c.helperChecked = time.Time{}
	c.helperMtime = time.Time{}
	c.mu.Unlock()
}

func (c *SystemController) runCtl(args ...string) (string, error) {
	if !c.isHelperInstalled() {
		return "", fmt.Errorf("Системный компонент не настроен. Нажми «Настроить систему» на главном экране.")
	}
	fullArgs := append([]string{"-n", macHelperPath}, args...)
	cmd := exec.Command("/usr/bin/sudo", fullArgs...)
	out, err := cmd.CombinedOutput()
	text := strings.TrimSpace(string(out))
	if err != nil {
		if text == "" {
			return "", err
		}
		return text, fmt.Errorf("%s", extractLastMeaningfulLine(text))
	}
	return text, nil
}

func extractLastMeaningfulLine(s string) string {
	lines := strings.Split(s, "\n")
	for i := len(lines) - 1; i >= 0; i-- {
		l := strings.TrimSpace(lines[i])
		if l != "" {
			return l
		}
	}
	return strings.TrimSpace(s)
}

func (c *SystemController) Status(clash *ClashClient) CtlStatus {
	helperOK := c.isHelperInstalled()
	_, sbErr := os.Stat(c.paths.Singbox)

	st := CtlStatus{
		ClashApiUp:      clash.IsUp(),
		ActiveInterface: "en0",
		NetworkService:  "macOS",
		IsAdmin:         helperOK,
		SingboxFound:    sbErr == nil,
		WintunFound:     true, // Wintun is Windows-only
	}

	if !helperOK {
		return st
	}

	out, err := c.runCtl("status")
	if err != nil || out == "" {
		return st
	}
	var parsed macCtlStatusJSON
	if json.Unmarshal([]byte(out), &parsed) == nil {
		st.VpnRunning = parsed.VpnRunning
		st.PID = parsed.PID
		st.KillSwitchEnabled = parsed.KillSwitchEnabled
		st.FirewallLoaded = parsed.PfAnchorLoaded
		st.ClashApiUp = parsed.ClashApiUp || st.ClashApiUp
		if parsed.ActiveInterface != "" {
			st.ActiveInterface = parsed.ActiveInterface
		}
		if parsed.NetworkService != "" {
			st.NetworkService = parsed.NetworkService
		}
		st.DirectDNS = parsed.DirectDNS
	}
	return st
}

func (c *SystemController) SetupSystem() error {
	scriptPath := filepath.Join(c.paths.BundledDir(), "scripts", "install-system.sh")
	if _, err := os.Stat(scriptPath); err != nil {
		// Dev fallback when running directly from repository
		cand := filepath.Join(c.paths.ExeDir, "..", "..", "client-mac", "install-system.sh")
		if _, err2 := os.Stat(cand); err2 == nil {
			scriptPath = cand
		} else {
			return fmt.Errorf("Скрипт установки не найден внутри приложения (%s)", scriptPath)
		}
	}

	appBundle := c.paths.AppBundle
	if appBundle == "" {
		appBundle = "/Applications/SkrepaTunnel.app"
	}

	curUser := os.Getenv("USER")
	if u, err := user.Current(); err == nil && u.Username != "" {
		curUser = u.Username
	}

	shellCmd := fmt.Sprintf(
		"/bin/bash '%s' --app-bundle '%s' --data-dir '%s' --user '%s'",
		escapeSingleQuotes(scriptPath),
		escapeSingleQuotes(appBundle),
		escapeSingleQuotes(c.paths.DataDir),
		escapeSingleQuotes(curUser),
	)
	appleScript := fmt.Sprintf(`do shell script "%s" with administrator privileges`, escapeAppleScript(shellCmd))

	cmd := exec.Command("/usr/bin/osascript", "-e", appleScript)
	out, err := cmd.CombinedOutput()
	c.invalidateHelperCache()
	if err != nil {
		txt := strings.TrimSpace(string(out))
		if strings.Contains(txt, "-128") || strings.Contains(strings.ToLower(txt), "cancel") {
			return fmt.Errorf("Настройка отменена")
		}
		if txt == "" {
			return err
		}
		return fmt.Errorf("Ошибка настройки: %s", extractLastMeaningfulLine(txt))
	}
	if !c.isHelperInstalled() {
		return fmt.Errorf("Системный компонент установился не полностью")
	}
	return nil
}

func (c *SystemController) Start(_ *ClashClient) error {
	_, err := c.runCtl("start")
	return err
}

func (c *SystemController) Stop() error {
	_, err := c.runCtl("stop")
	return err
}

func (c *SystemController) Reload(_ *ClashClient, resetCache bool) error {
	if !c.isHelperInstalled() {
		_, _, err := BuildConfigs(c.paths, "", c.paths.Singbox)
		return err
	}
	if resetCache {
		_, err := c.runCtl("reload", "--reset-cache")
		return err
	}
	_, err := c.runCtl("reload")
	return err
}

func (c *SystemController) KillSwitchOn() error {
	_, err := c.runCtl("killswitch-on")
	return err
}

func (c *SystemController) KillSwitchOff() error {
	_, err := c.runCtl("killswitch-off")
	return err
}

func (c *SystemController) EmergencyOff() error {
	if c.isHelperInstalled() {
		_, err := c.runCtl("emergency-off")
		return err
	}
	// If invoked directly as root (e.g. CLI --emergency-off)
	if os.Geteuid() == 0 {
		if _, err := os.Stat(macHelperPath); err == nil {
			out, err := exec.Command(macHelperPath, "emergency-off").CombinedOutput()
			if err != nil {
				return fmt.Errorf("%s", extractLastMeaningfulLine(string(out)))
			}
			return nil
		}
	}
	return fmt.Errorf("Системный компонент не настроен")
}

func (c *SystemController) GetLogs(maxLines int) string {
	if maxLines <= 0 {
		maxLines = 180
	}
	if c.isHelperInstalled() {
		if out, err := c.runCtl("logs", strconv.Itoa(maxLines)); err == nil && strings.TrimSpace(out) != "" {
			return out
		}
	}
	return readTailLines(macSystemLogFile, maxLines)
}

func escapeSingleQuotes(s string) string {
	return strings.ReplaceAll(s, "'", `'\''`)
}

func escapeAppleScript(s string) string {
	s = strings.ReplaceAll(s, `\`, `\\`)
	s = strings.ReplaceAll(s, `"`, `\"`)
	return s
}
