//go:build windows

package main

import (
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"syscall"
	"time"
	"unsafe"

	"golang.org/x/sys/windows"
)

const createNoWindow = 0x08000000

var (
	modShell32        = windows.NewLazySystemDLL("shell32.dll")
	procIsUserAnAdmin = modShell32.NewProc("IsUserAnAdmin")
	procShellExecuteW = modShell32.NewProc("ShellExecuteW")
	ksRuleNames       = []string{
		"SkrepaTunnel-KS-SingBox",
		"SkrepaTunnel-KS-TUN",
		"SkrepaTunnel-KS-DHCP",
		"SkrepaTunnel-KS-LAN-TCP",
		"SkrepaTunnel-KS-LAN-UDP",
		"SkrepaTunnel-KS-LAN-ICMPv4",
		"SkrepaTunnel-KS-LAN-ICMPv6",
		"SkrepaTunnel-KS-Loopback",
	}
)

func hideCmdWindow(cmd *exec.Cmd) {
	cmd.SysProcAttr = &syscall.SysProcAttr{
		HideWindow:    true,
		CreationFlags: createNoWindow,
	}
}

func IsWindowsAdmin() bool {
	ret, _, _ := procIsUserAnAdmin.Call()
	return ret != 0
}

// ElevateSelf relaunches SkrepaTunnel.exe via UAC ("runas"), preserving the user's --data-dir.
func ElevateSelf(dataDir string) error {
	exePath, err := os.Executable()
	if err != nil {
		return err
	}
	verb, _ := windows.UTF16PtrFromString("runas")
	file, _ := windows.UTF16PtrFromString(exePath)
	argsStr := fmt.Sprintf(`--data-dir "%s" --elevated-relaunch`, dataDir)
	args, _ := windows.UTF16PtrFromString(argsStr)
	dir, _ := windows.UTF16PtrFromString(filepath.Dir(exePath))

	ret, _, callErr := procShellExecuteW.Call(
		0,
		uintptr(unsafe.Pointer(verb)),
		uintptr(unsafe.Pointer(file)),
		uintptr(unsafe.Pointer(args)),
		uintptr(unsafe.Pointer(dir)),
		1, // SW_SHOWNORMAL
	)
	if ret <= 32 {
		if ret == 5 || ret == 1223 {
			return fmt.Errorf("Запрос прав администратора отменён")
		}
		return fmt.Errorf("Не удалось запросить права администратора (код %d: %v)", ret, callErr)
	}
	return nil
}

type ksStateFile struct {
	Enabled   bool      `json:"enabled"`
	UpdatedAt time.Time `json:"updated_at"`
}

type SystemController struct {
	mu          sync.Mutex
	paths       AppPaths
	proc        *exec.Cmd
	logFile     *os.File
	netMu       sync.Mutex
	cachedIface string
	cachedSvc   string
	cachedDNS   string
	netFetched  time.Time
}

func NewSystemController(paths AppPaths) *SystemController {
	return &SystemController{paths: paths}
}

func (c *SystemController) Status(clash *ClashClient) CtlStatus {
	c.mu.Lock()
	pid := 0
	running := false
	if c.proc != nil && c.proc.Process != nil {
		if c.proc.ProcessState == nil {
			pid = c.proc.Process.Pid
			running = true
		}
	}
	c.mu.Unlock()

	clashUp := clash.IsUp()
	if !running && clashUp {
		// An orphaned sing-box from a previous run is still alive
		running = true
	}

	ksEnabled := c.isKillSwitchMarked()
	iface, svc, dns := c.detectPhysicalNetCached(false)

	_, sbErr := os.Stat(c.paths.Singbox)
	_, wtErr := os.Stat(c.paths.WintunDLL)

	return CtlStatus{
		VpnRunning:        running,
		PID:               pid,
		KillSwitchEnabled: ksEnabled,
		FirewallLoaded:    ksEnabled,
		ClashApiUp:        clashUp,
		ActiveInterface:   iface,
		NetworkService:    svc,
		DirectDNS:         dns,
		IsAdmin:           IsWindowsAdmin(),
		SingboxFound:      sbErr == nil,
		WintunFound:       wtErr == nil,
	}
}

func (c *SystemController) isKillSwitchMarked() bool {
	data, err := os.ReadFile(c.paths.KSStatePath())
	if err != nil {
		return false
	}
	var st ksStateFile
	if json.Unmarshal(data, &st) != nil {
		return false
	}
	return st.Enabled
}

func (c *SystemController) detectPhysicalNetCached(force bool) (iface, service, dns string) {
	c.netMu.Lock()
	if !force && time.Since(c.netFetched) < 20*time.Second && c.cachedIface != "" {
		iface, service, dns = c.cachedIface, c.cachedSvc, c.cachedDNS
		c.netMu.Unlock()
		return
	}
	c.netMu.Unlock()

	ps := `$r = Get-NetRoute -AddressFamily IPv4 -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Sort-Object RouteMetric, InterfaceMetric | Where-Object { $_.InterfaceAlias -notmatch 'SkrepaTunnel|Wintun|WireGuard|Loopback|vEthernet' } | Select-Object -First 1; if ($r) { $a = Get-NetAdapter -InterfaceIndex $r.InterfaceIndex -ErrorAction SilentlyContinue; $d = (Get-DnsClientServerAddress -InterfaceIndex $r.InterfaceIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue).ServerAddresses | Where-Object { $_ -and $_ -ne '172.19.0.2' -and $_ -ne '127.0.0.1' } | Select-Object -First 1; "$($r.InterfaceAlias)|$($a.InterfaceDescription)|$d" }`
	cmd := exec.Command("powershell.exe", "-NoProfile", "-NonInteractive", "-WindowStyle", "Hidden", "-Command", ps)
	hideCmdWindow(cmd)
	out, err := cmd.Output()

	iface = "Ethernet"
	service = "Сеть Windows"
	dns = ""

	if err == nil {
		line := strings.TrimSpace(string(out))
		if line != "" {
			parts := strings.SplitN(line, "|", 3)
			if len(parts) >= 1 && strings.TrimSpace(parts[0]) != "" {
				iface = strings.TrimSpace(parts[0])
			}
			if len(parts) >= 2 && strings.TrimSpace(parts[1]) != "" {
				service = strings.TrimSpace(parts[1])
			} else {
				service = iface
			}
			if len(parts) >= 3 {
				dns = strings.TrimSpace(parts[2])
			}
		}
	}

	c.netMu.Lock()
	c.cachedIface = iface
	c.cachedSvc = service
	c.cachedDNS = dns
	c.netFetched = time.Now()
	c.netMu.Unlock()
	return iface, service, dns
}

func (c *SystemController) Start(clash *ClashClient) error {
	if !IsWindowsAdmin() {
		return fmt.Errorf("Нужны права администратора. Нажми «Настроить систему» на главном экране.")
	}
	if _, err := os.Stat(c.paths.Singbox); err != nil {
		return fmt.Errorf("Не найден файл %s", c.paths.Singbox)
	}
	if _, err := os.Stat(c.paths.WintunDLL); err != nil {
		return fmt.Errorf("Не найден драйвер %s", c.paths.WintunDLL)
	}

	_, _, dns := c.detectPhysicalNetCached(true)
	if _, _, err := BuildConfigs(c.paths, dns, c.paths.Singbox); err != nil {
		return err
	}

	_ = c.stopProcesses()
	c.rotateLogIfBig()

	logF, err := os.OpenFile(c.paths.LogFilePath(), os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o644)
	if err != nil {
		return fmt.Errorf("Не удалось открыть лог: %w", err)
	}

	cmd := exec.Command(c.paths.Singbox, "run", "-c", c.paths.ClientCfgPath())
	cmd.Dir = filepath.Dir(c.paths.Singbox)
	cmd.Stdout = logF
	cmd.Stderr = logF
	hideCmdWindow(cmd)

	if err := cmd.Start(); err != nil {
		logF.Close()
		return fmt.Errorf("Не удалось запустить sing-box.exe: %w", err)
	}

	c.mu.Lock()
	c.proc = cmd
	c.logFile = logF
	c.mu.Unlock()

	// Reap process in background when it exits
	go func(p *exec.Cmd, f *os.File) {
		_ = p.Wait()
		c.mu.Lock()
		if c.proc == p {
			c.proc = nil
		}
		if c.logFile == f {
			_ = f.Close()
			c.logFile = nil
		}
		c.mu.Unlock()
	}(cmd, logF)

	flushWindowsDNS()

	// Wait up to 6 seconds for Clash API to come up
	for i := 0; i < 24; i++ {
		if clash.IsUp() {
			return nil
		}
		c.mu.Lock()
		exited := c.proc == nil
		c.mu.Unlock()
		if exited {
			break
		}
		time.Sleep(250 * time.Millisecond)
	}

	_ = c.stopProcesses()
	flushWindowsDNS()
	return fmt.Errorf("sing-box не запустился вовремя. Подробности:\n%s", tailFileString(c.paths.LogFilePath(), 15))
}

func (c *SystemController) Stop() error {
	err := c.stopProcesses()
	flushWindowsDNS()
	return err
}

func (c *SystemController) Reload(clash *ClashClient, resetCache bool) error {
	_, _, dns := c.detectPhysicalNetCached(true)
	if _, _, err := BuildConfigs(c.paths, dns, c.paths.Singbox); err != nil {
		return err
	}
	if resetCache {
		_ = os.Remove(c.paths.CacheDBPath())
	}
	st := c.Status(clash)
	if st.VpnRunning {
		return c.Start(clash)
	}
	return nil
}

func (c *SystemController) stopProcesses() error {
	c.mu.Lock()
	proc := c.proc
	c.proc = nil
	logF := c.logFile
	c.logFile = nil
	c.mu.Unlock()

	if proc != nil && proc.Process != nil {
		_ = proc.Process.Kill()
	}
	if logF != nil {
		_ = logF.Close()
	}

	// Kill any orphaned sing-box.exe using our client-config.json
	ps := fmt.Sprintf(`Get-CimInstance Win32_Process -Filter "Name='sing-box.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -like '*client-config.json*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }`)
	cmd := exec.Command("powershell.exe", "-NoProfile", "-NonInteractive", "-WindowStyle", "Hidden", "-Command", ps)
	hideCmdWindow(cmd)
	_ = cmd.Run()
	time.Sleep(300 * time.Millisecond)
	return nil
}

func (c *SystemController) KillSwitchOn() error {
	if !IsWindowsAdmin() {
		return fmt.Errorf("Для Kill Switch нужны права администратора")
	}
	absSingbox, err := filepath.Abs(c.paths.Singbox)
	if err != nil {
		absSingbox = c.paths.Singbox
	}

	// Remove any previous SkrepaTunnel-KS-* rules before recreating
	c.deleteAllKSRules()

	rules := [][]string{
		{"advfirewall", "firewall", "add", "rule", "name=SkrepaTunnel-KS-SingBox", "dir=out", "action=allow", "program=" + absSingbox, "profile=any", "enable=yes"},
		{"advfirewall", "firewall", "add", "rule", "name=SkrepaTunnel-KS-TUN", "dir=out", "action=allow", "localip=172.19.0.1/30", "profile=any", "enable=yes"},
		{"advfirewall", "firewall", "add", "rule", "name=SkrepaTunnel-KS-DHCP", "dir=out", "action=allow", "protocol=UDP", "localport=68", "remoteport=67", "profile=any", "enable=yes"},
		{"advfirewall", "firewall", "add", "rule", "name=SkrepaTunnel-KS-LAN-TCP", "dir=out", "action=allow", "protocol=TCP", "remoteip=10.0.0.0/8,172.16.0.0/12,192.168.0.0/16,169.254.0.0/16,224.0.0.0/4,255.255.255.255,fe80::/10,fc00::/7,ff00::/8", "remoteport=1-52,54-65535", "profile=any", "enable=yes"},
		{"advfirewall", "firewall", "add", "rule", "name=SkrepaTunnel-KS-LAN-UDP", "dir=out", "action=allow", "protocol=UDP", "remoteip=10.0.0.0/8,172.16.0.0/12,192.168.0.0/16,169.254.0.0/16,224.0.0.0/4,255.255.255.255,fe80::/10,fc00::/7,ff00::/8", "remoteport=1-52,54-65535", "profile=any", "enable=yes"},
		{"advfirewall", "firewall", "add", "rule", "name=SkrepaTunnel-KS-LAN-ICMPv4", "dir=out", "action=allow", "protocol=icmpv4", "remoteip=10.0.0.0/8,172.16.0.0/12,192.168.0.0/16", "profile=any", "enable=yes"},
		{"advfirewall", "firewall", "add", "rule", "name=SkrepaTunnel-KS-LAN-ICMPv6", "dir=out", "action=allow", "protocol=icmpv6", "remoteip=fe80::/10,fc00::/7,ff00::/8", "profile=any", "enable=yes"},
		{"advfirewall", "firewall", "add", "rule", "name=SkrepaTunnel-KS-Loopback", "dir=out", "action=allow", "remoteip=127.0.0.0/8", "profile=any", "enable=yes"},
	}

	for _, args := range rules {
		if out, err := runNetsh(args...); err != nil {
			c.deleteAllKSRules()
			return fmt.Errorf("Ошибка правила Windows Firewall (%s): %s", strings.TrimPrefix(args[4], "name="), strings.SplitN(out, "\n", 2)[0])
		}
	}

	if out, err := runNetsh("advfirewall", "set", "allprofiles", "state", "on"); err != nil {
		c.deleteAllKSRules()
		return fmt.Errorf("Не удалось включить Windows Firewall: %s", out)
	}
	if out, err := runNetsh("advfirewall", "set", "allprofiles", "firewallpolicy", "blockinbound,blockoutbound"); err != nil {
		c.deleteAllKSRules()
		return fmt.Errorf("Не удалось применить политику Kill Switch: %s", out)
	}

	_ = writeJSONAtomic(c.paths.KSStatePath(), ksStateFile{Enabled: true, UpdatedAt: time.Now()}, 0o644)
	return nil
}

func (c *SystemController) KillSwitchOff() error {
	if !IsWindowsAdmin() {
		return fmt.Errorf("Для отключения Kill Switch нужны права администратора")
	}
	_, _ = runNetsh("advfirewall", "set", "allprofiles", "firewallpolicy", "blockinbound,allowoutbound")
	c.deleteAllKSRules()
	_ = os.Remove(c.paths.KSStatePath())
	return nil
}

func (c *SystemController) EmergencyOff() error {
	_ = c.stopProcesses()
	if IsWindowsAdmin() {
		_, _ = runNetsh("advfirewall", "set", "allprofiles", "firewallpolicy", "blockinbound,allowoutbound")
		c.deleteAllKSRules()
		_ = os.Remove(c.paths.KSStatePath())
	}
	flushWindowsDNS()
	return nil
}

func (c *SystemController) deleteAllKSRules() {
	for _, name := range ksRuleNames {
		_, _ = runNetsh("advfirewall", "firewall", "delete", "rule", "name="+name)
	}
}

func runNetsh(args ...string) (string, error) {
	cmd := exec.Command("netsh.exe", args...)
	hideCmdWindow(cmd)
	out, err := cmd.CombinedOutput()
	return strings.TrimSpace(string(out)), err
}

func flushWindowsDNS() {
	cmd := exec.Command("ipconfig.exe", "/flushdns")
	hideCmdWindow(cmd)
	_ = cmd.Run()
}

func (c *SystemController) rotateLogIfBig() {
	info, err := os.Stat(c.paths.LogFilePath())
	if err != nil || info.Size() <= 5*1024*1024 {
		return
	}
	tail := tailFileString(c.paths.LogFilePath(), 500)
	_ = os.WriteFile(c.paths.LogFilePath(), []byte(tail+"\n"), 0o644)
}

func tailFileString(path string, maxLines int) string {
	data, err := os.ReadFile(path)
	if err != nil {
		return ""
	}
	lines := strings.Split(strings.TrimRight(string(data), "\r\n"), "\n")
	if len(lines) > maxLines {
		lines = lines[len(lines)-maxLines:]
	}
	return strings.Join(lines, "\n")
}
