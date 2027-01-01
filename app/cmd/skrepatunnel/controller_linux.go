//go:build linux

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
	linuxHelperPath        = "/usr/libexec/skrepatunnel/skrepa-ctl"
	linuxInstalledSingbox  = "/usr/libexec/skrepatunnel/sing-box"
	linuxInstalledBuilder  = "/usr/libexec/skrepatunnel/skrepa-builder"
	linuxSudoersFile       = "/etc/sudoers.d/skrepatunnel"
	linuxRequiredHelperVer = 1
	linuxSystemLogFile     = "/var/log/skrepatunnel-singbox.log"
)

type linuxCtlStatusJSON struct {
	VpnRunning        bool   `json:"vpn_running"`
	PID               int    `json:"pid"`
	KillSwitchEnabled bool   `json:"killswitch_enabled"`
	FirewallLoaded    bool   `json:"firewall_loaded"`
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

	for _, p := range []string{linuxHelperPath, linuxInstalledSingbox, linuxInstalledBuilder} {
		info, err := os.Stat(p)
		if err != nil || info.IsDir() || info.Mode()&0o111 == 0 {
			c.cachedHelper = false
			c.helperMtime = time.Time{}
			return false
		}
	}

	info, err := os.Stat(linuxHelperPath)
	if err != nil {
		c.cachedHelper = false
		return false
	}

	raw, err := os.ReadFile(linuxHelperPath)
	if err != nil || !strings.Contains(string(raw), fmt.Sprintf("SKREPA_HELPER_VERSION=%d", linuxRequiredHelperVer)) {
		c.cachedHelper = false
		c.helperMtime = time.Time{}
		return false
	}

	// Verify passwordless sudo rule works for current user (installed by install-system.sh or .deb postinst)
	if os.Geteuid() != 0 {
		cmd := exec.Command("sudo", "-n", linuxHelperPath, "status")
		if err := cmd.Run(); err != nil {
			c.cachedHelper = false
			return false
		}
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
	var cmd *exec.Cmd
	if os.Geteuid() == 0 {
		cmd = exec.Command(linuxHelperPath, args...)
	} else {
		fullArgs := append([]string{"-n", linuxHelperPath}, args...)
		cmd = exec.Command("sudo", fullArgs...)
	}
	out, err := cmd.CombinedOutput()
	text := strings.TrimSpace(string(out))
	if err != nil {
		if text == "" {
			return "", err
		}
		return text, fmt.Errorf("%s", extractLastLine(text))
	}
	return text, nil
}

func extractLastLine(s string) string {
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
		ActiveInterface: "eth0",
		NetworkService:  "Linux",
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
	var parsed linuxCtlStatusJSON
	if json.Unmarshal([]byte(out), &parsed) == nil {
		st.VpnRunning = parsed.VpnRunning
		st.PID = parsed.PID
		st.KillSwitchEnabled = parsed.KillSwitchEnabled
		st.FirewallLoaded = parsed.FirewallLoaded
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
	scriptCandidates := []string{
		filepath.Join(c.paths.BundledDir(), "scripts", "install-system.sh"),
		"/usr/lib/skrepatunnel/scripts/install-system.sh",
		filepath.Join(c.paths.ExeDir, "..", "..", "client-linux", "install-system.sh"),
	}
	scriptPath := ""
	for _, cand := range scriptCandidates {
		if _, err := os.Stat(cand); err == nil {
			scriptPath = cand
			break
		}
	}
	if scriptPath == "" {
		return fmt.Errorf("Скрипт настройки системы не найден")
	}

	curUser := os.Getenv("USER")
	if u, err := user.Current(); err == nil && u.Username != "" {
		curUser = u.Username
	}

	var cmd *exec.Cmd
	args := []string{"/bin/bash", scriptPath, "--app-dir", c.paths.BundledDir(), "--data-dir", c.paths.DataDir, "--user", curUser}
	if os.Geteuid() == 0 {
		cmd = exec.Command(args[0], args[1:]...)
	} else {
		pkexecPath, err := exec.LookPath("pkexec")
		if err != nil {
			return fmt.Errorf("Не найден pkexec (Polkit). Выполни в терминале: sudo %s --app-dir %q --data-dir %q --user %q", scriptPath, c.paths.BundledDir(), c.paths.DataDir, curUser)
		}
		cmd = exec.Command(pkexecPath, args...)
	}

	out, err := cmd.CombinedOutput()
	c.invalidateHelperCache()
	if err != nil {
		txt := strings.TrimSpace(string(out))
		if strings.Contains(txt, "dismissed") || strings.Contains(txt, "126") {
			return fmt.Errorf("Настройка отменена")
		}
		if txt == "" {
			return err
		}
		return fmt.Errorf("Ошибка настройки: %s", extractLastLine(txt))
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
	if os.Geteuid() == 0 {
		if _, err := os.Stat(linuxHelperPath); err == nil {
			out, err := exec.Command(linuxHelperPath, "emergency-off").CombinedOutput()
			if err != nil {
				return fmt.Errorf("%s", extractLastLine(string(out)))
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
	return readTailLines(linuxSystemLogFile, maxLines)
}
