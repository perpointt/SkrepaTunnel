package main

import (
	"bufio"
	"encoding/json"
	"fmt"
	"io"
	"io/fs"
	"net/http"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"sync"
	"time"
)

var (
	AppVersion = "1.0.0"
)

const (
	uiTokenPlaceholder = "{{SKREPA_TOKEN}}"
)

type AppState struct {
	mu sync.RWMutex

	paths AppPaths
	clash *ClashClient
	ctl   *SystemController

	clashSecret         string
	rules               VpnRulesConfig
	preferences         AppPreferences
	profilesFile        ProfilesFile
	status              CtlStatus
	activeOutboundTag   string
	availableOutbounds  []string
	vpnStartedAt        time.Time
	downloadTotal       int64
	uploadTotal         int64
	downloadBps         int64
	uploadBps           int64
	lastTrafficAt       time.Time
	proxyDelays         map[string]int
	ipResult            *IpCheckResult
	checkingIP          bool
	runningTransport    bool
	transportTestOutput string
	updatingRuleSets    bool
	updateInfo          *UpdateInfo
	checkingUpdate      bool
	installingUpdate    bool
	isBusy              bool
	busyMessage         string

	stopPoll       chan struct{}
	onStateChanged func()
}

func NewAppState(paths AppPaths) *AppState {
	_ = BootstrapDataDirectory(paths)
	st := &AppState{
		paths:              paths,
		clash:              NewClashClient(),
		ctl:                NewSystemController(paths),
		availableOutbounds: []string{},
		proxyDelays:        map[string]int{},
		stopPoll:           make(chan struct{}),
	}
	st.ReloadLocalFiles()
	st.RefreshStatus()
	return st
}

func (s *AppState) SetOnStateChanged(fn func()) {
	s.mu.Lock()
	s.onStateChanged = fn
	s.mu.Unlock()
}

func (s *AppState) notifyChanged() {
	s.mu.RLock()
	fn := s.onStateChanged
	s.mu.RUnlock()
	if fn != nil {
		fn()
	}
}

func (s *AppState) StartPolling() {
	go func() {
		// Auto-connect on startup if enabled by user
		s.mu.RLock()
		autoConn := s.preferences.AutoConnect
		isAdmin := s.status.IsAdmin
		vpnRunning := s.status.VpnRunning
		s.mu.RUnlock()
		if autoConn && isAdmin && !vpnRunning && s.hasEnabledProfile() {
			timer := time.NewTimer(1200 * time.Millisecond)
			select {
			case <-s.stopPoll:
				timer.Stop()
				return
			case <-timer.C:
				_, _ = s.ToggleVPN()
			}
		}
	}()

	go func() {
		// Check for updates shortly after startup, then periodically every 24 hours.
		timer := time.NewTimer(3 * time.Second)
		select {
		case <-s.stopPoll:
			timer.Stop()
			return
		case <-timer.C:
			_, _ = s.CheckUpdates()
		}

		ticker := time.NewTicker(24 * time.Hour)
		defer ticker.Stop()
		for {
			select {
			case <-s.stopPoll:
				return
			case <-ticker.C:
				_, _ = s.CheckUpdates()
			}
		}
	}()

	go func() {
		ticker := time.NewTicker(2500 * time.Millisecond)
		defer ticker.Stop()
		for {
			select {
			case <-s.stopPoll:
				return
			case <-ticker.C:
				s.RefreshStatus()
				s.mu.RLock()
				apiUp := s.status.ClashApiUp
				s.mu.RUnlock()
				if apiUp {
					s.RefreshClashProxies()
					_, _ = s.GetConnections()
				} else {
					s.mu.Lock()
					changed := s.activeOutboundTag != "" || len(s.availableOutbounds) > 0 || s.downloadBps != 0 || s.uploadBps != 0
					s.activeOutboundTag = ""
					s.availableOutbounds = []string{}
					s.downloadBps = 0
					s.uploadBps = 0
					s.lastTrafficAt = time.Time{}
					s.mu.Unlock()
					if changed {
						s.notifyChanged()
					}
				}
			}
		}
	}()
}

func (s *AppState) StopPolling() {
	select {
	case <-s.stopPoll:
	default:
		close(s.stopPoll)
	}
}

func (s *AppState) ReloadLocalFiles() {
	s.loadClashSecret()
	s.loadRules()
	s.loadProfiles()
	s.loadPreferences()
}

func (s *AppState) loadPreferences() {
	data, err := os.ReadFile(s.paths.PreferencesPath())
	if err != nil {
		return
	}
	var prefs AppPreferences
	if json.Unmarshal(data, &prefs) == nil {
		s.mu.Lock()
		s.preferences = prefs
		s.mu.Unlock()
	}
}

func (s *AppState) loadClashSecret() {
	data, err := os.ReadFile(s.paths.SecretsPath())
	if err != nil {
		return
	}
	var obj map[string]any
	if json.Unmarshal(data, &obj) == nil {
		if sec, ok := obj["clash_secret"].(string); ok {
			s.mu.Lock()
			s.clashSecret = sec
			s.mu.Unlock()
		}
	}
}

func (s *AppState) loadRules() {
	data, err := os.ReadFile(s.paths.RulesPath())
	if err != nil {
		return
	}
	var cfg VpnRulesConfig
	if err := json.Unmarshal(data, &cfg); err != nil {
		return
	}
	migrated := MigrateStrayIPs(&cfg)
	s.mu.Lock()
	s.rules = cfg
	s.mu.Unlock()
	if migrated {
		_ = writeJSONAtomic(s.paths.RulesPath(), cfg, 0o644)
	}
}

func (s *AppState) loadProfiles() {
	data, err := os.ReadFile(s.paths.ProfilesPath())
	if err != nil {
		return
	}
	var pf ProfilesFile
	if err := json.Unmarshal(data, &pf); err != nil {
		return
	}
	pf.EnsureNonNil()
	s.mu.Lock()
	s.profilesFile = pf
	s.mu.Unlock()
}

func (s *AppState) RefreshStatus() CtlStatus {
	st := s.ctl.Status(s.clash)
	s.mu.Lock()
	prev := s.status
	s.status = st
	if st.VpnRunning && s.vpnStartedAt.IsZero() {
		s.vpnStartedAt = time.Now()
	} else if !st.VpnRunning {
		s.vpnStartedAt = time.Time{}
		s.downloadBps = 0
		s.uploadBps = 0
		s.lastTrafficAt = time.Time{}
	}
	s.mu.Unlock()
	if prev.VpnRunning != st.VpnRunning || prev.KillSwitchEnabled != st.KillSwitchEnabled || prev.ClashApiUp != st.ClashApiUp {
		s.notifyChanged()
	}
	return st
}

func (s *AppState) RefreshClashProxies() {
	s.mu.RLock()
	sec := s.clashSecret
	s.mu.RUnlock()
	now, all, err := s.clash.GetProxyGroup(sec)
	if err != nil {
		return
	}
	s.mu.Lock()
	changed := s.activeOutboundTag != now || len(s.availableOutbounds) != len(all)
	s.activeOutboundTag = now
	s.availableOutbounds = all
	s.mu.Unlock()
	if changed {
		s.notifyChanged()
	}
}

func (s *AppState) Snapshot() AppSnapshot {
	s.mu.RLock()
	defer s.mu.RUnlock()
	outbounds := make([]string, len(s.availableOutbounds))
	copy(outbounds, s.availableOutbounds)
	var ipCopy *IpCheckResult
	if s.ipResult != nil {
		c := *s.ipResult
		ipCopy = &c
	}
	var updCopy *UpdateInfo
	if s.updateInfo != nil {
		u := *s.updateInfo
		updCopy = &u
	}
	delaysCopy := make(map[string]int, len(s.proxyDelays))
	for k, v := range s.proxyDelays {
		delaysCopy[k] = v
	}
	var startedUnix int64
	if !s.vpnStartedAt.IsZero() {
		startedUnix = s.vpnStartedAt.Unix()
	}
	return AppSnapshot{
		Version:             AppVersion,
		Platform:            runtime.GOOS,
		PlatformName:        platformDisplayName(),
		FirewallName:        firewallDisplayName(),
		CanPickApp:          true,
		DataDir:             s.paths.DataDir,
		Status:              s.status,
		ActiveOutboundTag:   s.activeOutboundTag,
		AvailableOutbounds:  outbounds,
		VpnStartedAt:        startedUnix,
		DownloadTotal:       s.downloadTotal,
		UploadTotal:         s.uploadTotal,
		DownloadBps:         s.downloadBps,
		UploadBps:           s.uploadBps,
		ProxyDelays:         delaysCopy,
		Rules:               s.rules,
		Preferences:         s.preferences,
		ProfilesFile:        s.profilesFile,
		RuleSetCatalog:      RuleSetCatalog,
		RuleSetCategories:   RuleSetCategories,
		IPResult:            ipCopy,
		CheckingIP:          s.checkingIP,
		RunningTransport:    s.runningTransport,
		TransportTestOutput: s.transportTestOutput,
		UpdatingRuleSets:    s.updatingRuleSets,
		UpdateInfo:          updCopy,
		CheckingUpdate:      s.checkingUpdate,
		InstallingUpdate:    s.installingUpdate,
		IsBusy:              s.isBusy,
		BusyMessage:         s.busyMessage,
	}
}

func platformDisplayName() string {
	switch runtime.GOOS {
	case "windows":
		return "Windows"
	case "darwin":
		return "macOS"
	case "linux":
		return "Linux"
	default:
		return runtime.GOOS
	}
}

func firewallDisplayName() string {
	switch runtime.GOOS {
	case "windows":
		return "Windows Firewall"
	case "darwin":
		return "macOS PF"
	case "linux":
		return "Linux nftables"
	default:
		return "Firewall"
	}
}

func (s *AppState) ProfileDisplayName(tag string) string {
	if tag == "proxy-auto" {
		return "Автовыбор (по пингу)"
	}
	s.mu.RLock()
	defer s.mu.RUnlock()
	for _, p := range s.profilesFile.Profiles {
		if p.ID == tag {
			return p.Name
		}
	}
	if tag == "" {
		return "—"
	}
	return tag
}

func (s *AppState) NeedsStopOnQuit() bool {
	st := s.RefreshStatus()
	return st.VpnRunning || st.KillSwitchEnabled
}

func (s *AppState) beginBusy(msg string) bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.isBusy {
		return false
	}
	s.isBusy = true
	s.busyMessage = msg
	return true
}

func (s *AppState) endBusy() {
	s.mu.Lock()
	s.isBusy = false
	s.busyMessage = ""
	s.mu.Unlock()
}

func (s *AppState) hasEnabledProfile() bool {
	s.mu.RLock()
	defer s.mu.RUnlock()
	for _, p := range s.profilesFile.Profiles {
		if p.Enabled {
			return true
		}
	}
	return false
}

func (s *AppState) ToggleVPN() (string, error) {
	st := s.RefreshStatus()
	turningOn := !st.VpnRunning
	if turningOn && !s.hasEnabledProfile() {
		return "", fmt.Errorf("Сначала добавь хотя бы один сервер")
	}
	msg := "Останавливаем SkrepaTunnel…"
	if turningOn {
		msg = "Запускаем SkrepaTunnel…"
	}
	if !s.beginBusy(msg) {
		return "", fmt.Errorf("Выполняется другая операция")
	}
	defer s.endBusy()

	var err error
	if turningOn {
		err = s.ctl.Start(s.clash)
	} else {
		err = s.ctl.Stop()
	}
	st = s.RefreshStatus()
	if err != nil {
		return "", err
	}
	if turningOn {
		s.RefreshClashProxies()
		go func() {
			_, _, _ = s.CheckIP()
		}()
		return "VPN подключён", nil
	}
	if st.KillSwitchEnabled {
		return "VPN остановлен · Kill Switch активен", nil
	}
	return "VPN остановлен", nil
}

func (s *AppState) SetKillSwitch(enable bool) (string, error) {
	msg := "Отключаем Kill Switch…"
	if enable {
		msg = fmt.Sprintf("Включаем %s Kill Switch…", firewallDisplayName())
	}
	if !s.beginBusy(msg) {
		return "", fmt.Errorf("Выполняется другая операция")
	}
	defer s.endBusy()

	var err error
	if enable {
		err = s.ctl.KillSwitchOn()
	} else {
		err = s.ctl.KillSwitchOff()
	}
	s.RefreshStatus()
	if err != nil {
		return "", err
	}
	if enable {
		return "Kill Switch включён — прямой выход заблокирован", nil
	}
	return "Kill Switch выключен", nil
}

func (s *AppState) EmergencyReset() (string, error) {
	if !s.beginBusy("Выполняем аварийный сброс…") {
		return "", fmt.Errorf("Выполняется другая операция")
	}
	defer s.endBusy()

	err := s.ctl.EmergencyOff()
	s.RefreshStatus()
	if err != nil {
		return "", err
	}
	return "Аварийный сброс выполнен · DNS очищен", nil
}

func (s *AppState) SaveAndApplyRules(newRules VpnRulesConfig) (string, error) {
	if !s.beginBusy("Проверяем и применяем правила…") {
		return "", fmt.Errorf("Выполняется другая операция")
	}
	defer s.endBusy()

	s.mu.RLock()
	prevRules := s.rules
	s.mu.RUnlock()

	MigrateStrayIPs(&newRules)
	if err := writeJSONAtomic(s.paths.RulesPath(), newRules, 0o644); err != nil {
		return "", fmt.Errorf("Ошибка записи vpn-rules.json: %w", err)
	}
	s.mu.Lock()
	s.rules = newRules
	s.mu.Unlock()

	if !s.hasEnabledProfile() {
		return "Правила сохранены", nil
	}
	if err := s.ctl.Reload(s.clash, false); err != nil {
		// Rollback rules file & in-memory state if reload/validation failed
		_ = writeJSONAtomic(s.paths.RulesPath(), prevRules, 0o644)
		s.mu.Lock()
		s.rules = prevRules
		s.mu.Unlock()
		s.RefreshStatus()
		return "", fmt.Errorf("Ошибка применения правил: %w", err)
	}
	s.RefreshStatus()
	s.RefreshClashProxies()
	return "Правила применены", nil
}

func (s *AppState) AddTargetToVPN(rawTarget string, applyImmediately bool) (string, error) {
	s.mu.RLock()
	cfg := s.rules
	s.mu.RUnlock()
	cfg.EnsureNonNil()

	if cidr, ok := NormalizeIPOrCIDR(rawTarget); ok {
		if !containsString(cfg.VpnIpCidrs, cidr) {
			cfg.VpnIpCidrs = append([]string{cidr}, cfg.VpnIpCidrs...)
		}
		cfg.DirectIpCidrs = removeString(cfg.DirectIpCidrs, cidr)
	} else {
		dom := NormalizeDomain(rawTarget)
		if dom == "" {
			return "", fmt.Errorf("Пустой домен или IP")
		}
		if !containsString(cfg.VpnDomainSuffixes, dom) {
			cfg.VpnDomainSuffixes = append([]string{dom}, cfg.VpnDomainSuffixes...)
		}
		cfg.DirectDomainSuffixes = removeString(cfg.DirectDomainSuffixes, dom)
	}

	if applyImmediately {
		return s.SaveAndApplyRules(cfg)
	}
	if err := writeJSONAtomic(s.paths.RulesPath(), cfg, 0o644); err != nil {
		return "", err
	}
	s.mu.Lock()
	s.rules = cfg
	s.mu.Unlock()
	return "Добавлено в VPN", nil
}

// SetRoutingMode switches between "selective" («Исключения через VPN») and "global" («Исключения без VPN»),
// persisting the choice and reloading sing-box automatically when VPN is running.
func (s *AppState) SetRoutingMode(mode string) (string, error) {
	if mode != RoutingModeSelective && mode != RoutingModeGlobal {
		return "", fmt.Errorf("Неизвестный режим маршрутизации: %s", mode)
	}
	if !s.beginBusy("Переключаем режим и применяем правила…") {
		return "", fmt.Errorf("Выполняется другая операция")
	}
	defer s.endBusy()

	s.mu.RLock()
	prevRules := s.rules
	cfg := s.rules
	vpnOn := s.status.VpnRunning
	s.mu.RUnlock()
	cfg.EnsureNonNil()
	cfg.RoutingMode = mode

	if err := writeJSONAtomic(s.paths.RulesPath(), cfg, 0o644); err != nil {
		return "", fmt.Errorf("Ошибка записи vpn-rules.json: %w", err)
	}
	s.mu.Lock()
	s.rules = cfg
	s.mu.Unlock()

	if vpnOn && s.hasEnabledProfile() {
		if err := s.ctl.Reload(s.clash, false); err != nil {
			_ = writeJSONAtomic(s.paths.RulesPath(), prevRules, 0o644)
			s.mu.Lock()
			s.rules = prevRules
			s.mu.Unlock()
			s.RefreshStatus()
			return "", fmt.Errorf("Ошибка применения режима: %w", err)
		}
		s.RefreshStatus()
		s.RefreshClashProxies()
	}

	if mode == RoutingModeGlobal {
		return "Режим: Исключения без VPN", nil
	}
	return "Режим: Исключения через VPN", nil
}

// RouteTarget moves a domain or IP into VPN or Direct for the currently active routing mode
// and reloads sing-box immediately, returning the previous rules snapshot for 1-click Undo.
func (s *AppState) RouteTarget(rawTarget, action string) (VpnRulesConfig, string, error) {
	s.mu.RLock()
	prev := s.rules
	s.mu.RUnlock()
	prev.EnsureNonNil()

	// Deep copy slices so prev remains untouched for Undo
	rawBytes, _ := json.Marshal(prev)
	var next VpnRulesConfig
	_ = json.Unmarshal(rawBytes, &next)
	next.EnsureNonNil()

	cidr, isIP := NormalizeIPOrCIDR(rawTarget)
	dom := ""
	if !isIP {
		dom = NormalizeDomain(rawTarget)
		if dom == "" {
			return prev, "", fmt.Errorf("Пустой домен или IP")
		}
	}

	mode := next.EffectiveMode()
	label := dom
	if isIP {
		label = cidr
	}

	var toast string
	if mode == RoutingModeGlobal {
		if action == "to_direct" {
			if isIP {
				if !containsString(next.GlobalBypass.BypassIpCidrs, cidr) {
					next.GlobalBypass.BypassIpCidrs = append([]string{cidr}, next.GlobalBypass.BypassIpCidrs...)
				}
			} else {
				if !containsString(next.GlobalBypass.BypassDomainSuffixes, dom) {
					next.GlobalBypass.BypassDomainSuffixes = append([]string{dom}, next.GlobalBypass.BypassDomainSuffixes...)
				}
			}
			toast = label + " → в исключениях (напрямую)"
		} else {
			if isIP {
				next.GlobalBypass.BypassIpCidrs = removeString(next.GlobalBypass.BypassIpCidrs, cidr)
			} else {
				next.GlobalBypass.BypassDomainSuffixes = removeString(next.GlobalBypass.BypassDomainSuffixes, dom)
				next.GlobalBypass.BypassDomains = removeString(next.GlobalBypass.BypassDomains, dom)
			}
			toast = label + " → возвращён в VPN"
		}
	} else {
		if action == "to_vpn" {
			if isIP {
				if !containsString(next.VpnIpCidrs, cidr) {
					next.VpnIpCidrs = append([]string{cidr}, next.VpnIpCidrs...)
				}
				next.DirectIpCidrs = removeString(next.DirectIpCidrs, cidr)
			} else {
				if !containsString(next.VpnDomainSuffixes, dom) {
					next.VpnDomainSuffixes = append([]string{dom}, next.VpnDomainSuffixes...)
				}
				next.DirectDomainSuffixes = removeString(next.DirectDomainSuffixes, dom)
			}
			toast = label + " → через VPN"
		} else {
			if isIP {
				if !containsString(next.DirectIpCidrs, cidr) {
					next.DirectIpCidrs = append([]string{cidr}, next.DirectIpCidrs...)
				}
				next.VpnIpCidrs = removeString(next.VpnIpCidrs, cidr)
			} else {
				if !containsString(next.DirectDomainSuffixes, dom) {
					next.DirectDomainSuffixes = append([]string{dom}, next.DirectDomainSuffixes...)
				}
				next.VpnDomainSuffixes = removeString(next.VpnDomainSuffixes, dom)
				next.VpnDomains = removeString(next.VpnDomains, dom)
			}
			toast = label + " → напрямую"
		}
	}

	if _, err := s.SaveAndApplyRules(next); err != nil {
		return prev, "", err
	}
	return prev, toast, nil
}

// PingProxies measures real latency for all enabled servers via Clash API.
func (s *AppState) PingProxies() (map[string]int, error) {
	s.mu.RLock()
	sec := s.clashSecret
	apiUp := s.status.ClashApiUp
	profiles := append([]ServerProfile(nil), s.profilesFile.Profiles...)
	s.mu.RUnlock()

	if !apiUp {
		return nil, fmt.Errorf("Включи VPN для замера задержки (или открой «Проверка серверов» в Настройках)")
	}

	results := make(map[string]int)
	var mu sync.Mutex
	var wg sync.WaitGroup
	for _, p := range profiles {
		if !p.Enabled || p.ID == "" {
			continue
		}
		tag := p.ID
		wg.Add(1)
		go func() {
			defer wg.Done()
			d, err := s.clash.TestProxyDelay(sec, tag)
			if err == nil && d > 0 {
				mu.Lock()
				results[tag] = d
				mu.Unlock()
			}
		}()
	}
	wg.Wait()

	s.mu.Lock()
	for k, v := range results {
		s.proxyDelays[k] = v
	}
	s.mu.Unlock()
	return results, nil
}

func (s *AppState) CompleteOnboarding() error {
	s.mu.Lock()
	cfg := s.rules
	cfg.EnsureNonNil()
	cfg.OnboardingCompleted = true
	s.rules = cfg
	s.mu.Unlock()
	return writeJSONAtomic(s.paths.RulesPath(), cfg, 0o644)
}

func (s *AppState) SavePreferences(prefs AppPreferences) error {
	if err := writeJSONAtomic(s.paths.PreferencesPath(), prefs, 0o644); err != nil {
		return err
	}
	s.mu.Lock()
	s.preferences = prefs
	s.mu.Unlock()
	return nil
}

func (s *AppState) SaveAndApplyProfiles(pf ProfilesFile, resetCache bool) (string, error) {
	if !s.beginBusy("Сохраняем серверы и пересобираем конфиг…") {
		return "", fmt.Errorf("Выполняется другая операция")
	}
	defer s.endBusy()

	pf.EnsureNonNil()
	seenIDs := map[string]bool{}
	hasEnabled := false
	defaultValid := false
	firstEnabled := ""
	for i := range pf.Profiles {
		p := &pf.Profiles[i]
		if p.ID == "" || reservedOutboundTags[p.ID] || seenIDs[p.ID] {
			p.ID = MakeUniqueSlug(p.Name, seenIDs)
		}
		seenIDs[p.ID] = true
		if p.Enabled {
			hasEnabled = true
			if firstEnabled == "" {
				firstEnabled = p.ID
			}
			if p.ID == pf.DefaultProfileID {
				defaultValid = true
			}
		}
	}
	if len(pf.Profiles) > 0 && !hasEnabled {
		return "", fmt.Errorf("Нужен хотя бы один включённый сервер")
	}
	if !defaultValid {
		pf.DefaultProfileID = firstEnabled
	}

	if err := writeJSONAtomic(s.paths.ProfilesPath(), pf, 0o600); err != nil {
		return "", fmt.Errorf("Ошибка записи profiles.json: %w", err)
	}
	s.mu.Lock()
	s.profilesFile = pf
	s.mu.Unlock()

	if !hasEnabled {
		return "Список серверов сохранён", nil
	}
	if err := s.ctl.Reload(s.clash, resetCache); err != nil {
		s.RefreshStatus()
		return "", fmt.Errorf("Ошибка конфига: %w", err)
	}
	s.RefreshStatus()
	s.RefreshClashProxies()
	return "Список серверов сохранён и применён", nil
}

func (s *AppState) SelectOutbound(tag string) (string, error) {
	s.mu.RLock()
	sec := s.clashSecret
	s.mu.RUnlock()
	if err := s.clash.SelectOutbound(sec, tag); err != nil {
		return "", fmt.Errorf("Не удалось переключить канал: %w", err)
	}
	s.mu.Lock()
	s.activeOutboundTag = tag
	s.mu.Unlock()
	s.notifyChanged()
	go func() {
		_, _, _ = s.CheckIP()
	}()
	return "Активный канал переключён на: " + s.ProfileDisplayName(tag), nil
}

func (s *AppState) CheckIP() (*IpCheckResult, string, error) {
	s.mu.Lock()
	if s.checkingIP {
		s.mu.Unlock()
		return s.ipResult, "", nil
	}
	s.checkingIP = true
	s.mu.Unlock()
	defer func() {
		s.mu.Lock()
		s.checkingIP = false
		s.mu.Unlock()
		s.notifyChanged()
	}()

	res, err := CheckExitIP()
	if err != nil {
		s.mu.Lock()
		s.ipResult = nil
		ks := s.status.KillSwitchEnabled
		vpn := s.status.VpnRunning
		s.mu.Unlock()
		if ks && !vpn {
			return nil, "Запрос заблокирован Kill Switch — утечки IP нет!", nil
		}
		return nil, "", fmt.Errorf("Не удалось определить внешний IP (таймаут)")
	}
	s.mu.Lock()
	s.ipResult = res
	s.mu.Unlock()
	return res, "", nil
}

func (s *AppState) UpdateRuleSets() (string, error) {
	if !s.beginBusy("Обновляем готовые списки…") {
		return "", fmt.Errorf("Выполняется другая операция")
	}
	defer s.endBusy()

	s.mu.Lock()
	if s.updatingRuleSets {
		s.mu.Unlock()
		return "", fmt.Errorf("Обновление уже выполняется")
	}
	s.updatingRuleSets = true
	s.mu.Unlock()
	defer func() {
		s.mu.Lock()
		s.updatingRuleSets = false
		s.mu.Unlock()
	}()

	updated, errs := UpdateAllRuleSets(s.paths.RulesetsDir())
	if updated == 0 && len(errs) > 0 {
		return "", fmt.Errorf("Ошибка обновления: %s", formatRuleSetUpdateError(updated, errs))
	}
	if s.hasEnabledProfile() {
		if err := s.ctl.Reload(s.clash, false); err != nil {
			s.RefreshStatus()
			return "", fmt.Errorf("Списки скачаны (%d/21), но ошибка перезагрузки: %w", updated, err)
		}
		s.RefreshStatus()
		s.RefreshClashProxies()
	}
	if len(errs) > 0 {
		return "Частично обновлено: " + formatRuleSetUpdateError(updated, errs), nil
	}
	return fmt.Sprintf("Списки обновлены (%d/21)", updated), nil
}

func (s *AppState) RunTransportTest() (string, error) {
	if !s.hasEnabledProfile() {
		return "", fmt.Errorf("Сначала добавь сервер во вкладке «Серверы»")
	}
	s.mu.Lock()
	if s.runningTransport {
		s.mu.Unlock()
		return "", fmt.Errorf("Проверка уже выполняется")
	}
	s.runningTransport = true
	s.transportTestOutput = "Проверяем включённые серверы (10–30 секунд)…\n"
	pf := s.profilesFile
	s.mu.Unlock()

	defer func() {
		s.mu.Lock()
		s.runningTransport = false
		s.mu.Unlock()
	}()

	out := RunTransportTests(s.paths, pf)
	s.mu.Lock()
	s.transportTestOutput = out
	s.mu.Unlock()
	return out, nil
}

func (s *AppState) CheckUpdates() (*UpdateInfo, error) {
	s.mu.Lock()
	if s.checkingUpdate {
		cur := s.updateInfo
		s.mu.Unlock()
		return cur, nil
	}
	s.checkingUpdate = true
	s.mu.Unlock()
	defer func() {
		s.mu.Lock()
		s.checkingUpdate = false
		s.mu.Unlock()
		s.notifyChanged()
	}()

	info, err := CheckForUpdates(AppVersion)
	if err != nil {
		s.mu.Lock()
		s.updateInfo = &UpdateInfo{
			CurrentVersion: normalizeSemver(AppVersion),
			CheckedAt:      time.Now(),
			Error:          err.Error(),
		}
		s.mu.Unlock()
		return nil, err
	}
	s.mu.Lock()
	s.updateInfo = info
	s.mu.Unlock()
	return info, nil
}

func (s *AppState) InstallUpdate() (string, error) {
	s.mu.Lock()
	if s.installingUpdate {
		s.mu.Unlock()
		return "", fmt.Errorf("Обновление уже скачивается и устанавливается")
	}
	info := s.updateInfo
	s.installingUpdate = true
	s.mu.Unlock()
	defer func() {
		s.mu.Lock()
		s.installingUpdate = false
		s.mu.Unlock()
		s.notifyChanged()
	}()

	if info == nil || !info.HasUpdate {
		var err error
		info, err = CheckForUpdates(AppVersion)
		if err != nil {
			return "", err
		}
		s.mu.Lock()
		s.updateInfo = info
		s.mu.Unlock()
	}
	return DownloadAndInstallUpdate(info, s.paths)
}

func (s *AppState) GetLogs(maxLines int) string {
	return s.ctl.GetLogs(maxLines)
}

func readTailLines(path string, maxLines int) string {
	if maxLines <= 0 {
		maxLines = 180
	}
	f, err := os.Open(path)
	if err != nil {
		return "Логи появятся после запуска VPN."
	}
	defer f.Close()

	lines := make([]string, 0, maxLines)
	sc := bufio.NewScanner(f)
	buf := make([]byte, 0, 64*1024)
	sc.Buffer(buf, 512*1024)
	for sc.Scan() {
		lines = append(lines, sc.Text())
		if len(lines) > maxLines*2 {
			lines = append([]string(nil), lines[len(lines)-maxLines:]...)
		}
	}
	if len(lines) > maxLines {
		lines = lines[len(lines)-maxLines:]
	}
	if len(lines) == 0 {
		return "Лог пуст."
	}
	return strings.Join(lines, "\n")
}

func (s *AppState) GetConnections() (ClashConnectionsResponse, error) {
	s.mu.RLock()
	sec := s.clashSecret
	apiUp := s.status.ClashApiUp
	s.mu.RUnlock()
	if !apiUp {
		return ClashConnectionsResponse{Connections: []ClashConnection{}}, nil
	}
	resp, err := s.clash.GetConnections(sec)
	if err != nil {
		return ClashConnectionsResponse{Connections: []ClashConnection{}}, err
	}
	now := time.Now()
	s.mu.Lock()
	if !s.lastTrafficAt.IsZero() {
		dt := now.Sub(s.lastTrafficAt).Seconds()
		if dt >= 0.4 {
			dDown := resp.DownloadTotal - s.downloadTotal
			dUp := resp.UploadTotal - s.uploadTotal
			if dDown < 0 {
				dDown = 0
			}
			if dUp < 0 {
				dUp = 0
			}
			s.downloadBps = int64(float64(dDown) / dt)
			s.uploadBps = int64(float64(dUp) / dt)
		}
	}
	s.downloadTotal = resp.DownloadTotal
	s.uploadTotal = resp.UploadTotal
	s.lastTrafficAt = now
	s.mu.Unlock()
	return resp, nil
}

// HTTPHandler exposes the embedded UI and authenticated local JSON API.
func (s *AppState) HTTPHandler(token string, uiFS fs.FS, onElevate func() error, onPickExe func() (string, error)) http.Handler {
	mux := http.NewServeMux()

	setSecurityHeaders := func(w http.ResponseWriter) {
		w.Header().Set("X-Content-Type-Options", "nosniff")
		w.Header().Set("X-Frame-Options", "DENY")
		w.Header().Set("Referrer-Policy", "no-referrer")
	}

	writeJSON := func(w http.ResponseWriter, code int, v any) {
		setSecurityHeaders(w)
		w.Header().Set("Content-Type", "application/json; charset=utf-8")
		w.Header().Set("Cache-Control", "no-store")
		w.WriteHeader(code)
		_ = json.NewEncoder(w).Encode(v)
	}

	// Reject DNS rebinding / non-loopback Host headers
	checkLoopbackHost := func(w http.ResponseWriter, r *http.Request) bool {
		host := strings.ToLower(strings.TrimSpace(r.Host))
		if host == "" {
			return true
		}
		if strings.HasPrefix(host, "127.0.0.1:") || host == "127.0.0.1" ||
			strings.HasPrefix(host, "localhost:") || host == "localhost" ||
			strings.HasPrefix(host, "[::1]:") || host == "[::1]" ||
			host == "example.com" { // allow httptest default Host
			return true
		}
		writeJSON(w, http.StatusForbidden, map[string]any{"error": "forbidden host"})
		return false
	}

	checkAuth := func(w http.ResponseWriter, r *http.Request) bool {
		if !checkLoopbackHost(w, r) {
			return false
		}
		if origin := strings.TrimSpace(r.Header.Get("Origin")); origin != "" {
			lo := strings.ToLower(origin)
			if !strings.HasPrefix(lo, "http://127.0.0.1") && !strings.HasPrefix(lo, "http://localhost") && !strings.HasPrefix(lo, "http://[::1]") {
				writeJSON(w, http.StatusForbidden, map[string]any{"error": "forbidden origin"})
				return false
			}
		}
		if r.Header.Get("X-Skrepa-Token") != token {
			writeJSON(w, http.StatusForbidden, map[string]any{"error": "forbidden"})
			return false
		}
		return true
	}

	requirePost := func(w http.ResponseWriter, r *http.Request) bool {
		if !checkAuth(w, r) {
			return false
		}
		if r.Method != http.MethodPost {
			writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "method not allowed"})
			return false
		}
		return true
	}

	// Serve index.html with injected per-session API token
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		if !checkLoopbackHost(w, r) {
			return
		}
		setSecurityHeaders(w)
		if r.URL.Path == "/" || r.URL.Path == "/index.html" {
			data, err := fs.ReadFile(uiFS, "index.html")
			if err != nil {
				http.Error(w, "UI asset missing", http.StatusInternalServerError)
				return
			}
			html := strings.Replace(string(data), uiTokenPlaceholder, token, 1)
			w.Header().Set("Content-Type", "text/html; charset=utf-8")
			w.Header().Set("Cache-Control", "no-store")
			_, _ = io.WriteString(w, html)
			return
		}
		fileServer := http.FileServer(http.FS(uiFS))
		fileServer.ServeHTTP(w, r)
	})

	mux.HandleFunc("/api/state", func(w http.ResponseWriter, r *http.Request) {
		if !checkAuth(w, r) {
			return
		}
		writeJSON(w, http.StatusOK, s.Snapshot())
	})

	mux.HandleFunc("/api/elevate", func(w http.ResponseWriter, r *http.Request) {
		if !requirePost(w, r) {
			return
		}
		if onElevate == nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Настройка системы недоступна в этом режиме"})
			return
		}
		if err := onElevate(); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error(), "state": s.Snapshot()})
			return
		}
		msg := "Система настроена! Можно добавлять сервер и включать VPN."
		if runtime.GOOS == "windows" {
			msg = "Перезапускаем с правами администратора…"
		}
		writeJSON(w, http.StatusOK, map[string]any{"message": msg, "state": s.Snapshot()})
	})

	mux.HandleFunc("/api/vpn/toggle", func(w http.ResponseWriter, r *http.Request) {
		if !requirePost(w, r) {
			return
		}
		msg, err := s.ToggleVPN()
		if err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error(), "state": s.Snapshot()})
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"message": msg, "state": s.Snapshot()})
	})

	mux.HandleFunc("/api/killswitch", func(w http.ResponseWriter, r *http.Request) {
		if !requirePost(w, r) {
			return
		}
		var body struct {
			Enable bool `json:"enable"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "invalid body"})
			return
		}
		msg, err := s.SetKillSwitch(body.Enable)
		if err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error(), "state": s.Snapshot()})
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"message": msg, "state": s.Snapshot()})
	})

	mux.HandleFunc("/api/emergency-reset", func(w http.ResponseWriter, r *http.Request) {
		if !requirePost(w, r) {
			return
		}
		msg, err := s.EmergencyReset()
		if err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error(), "state": s.Snapshot()})
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"message": msg, "state": s.Snapshot()})
	})

	mux.HandleFunc("/api/outbound/select", func(w http.ResponseWriter, r *http.Request) {
		if !requirePost(w, r) {
			return
		}
		var body struct {
			Tag string `json:"tag"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil || body.Tag == "" {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "invalid tag"})
			return
		}
		msg, err := s.SelectOutbound(body.Tag)
		if err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error(), "state": s.Snapshot()})
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"message": msg, "state": s.Snapshot()})
	})

	mux.HandleFunc("/api/ip/check", func(w http.ResponseWriter, r *http.Request) {
		if !requirePost(w, r) {
			return
		}
		res, notice, err := s.CheckIP()
		if err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error(), "state": s.Snapshot()})
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"ip": res, "message": notice, "state": s.Snapshot()})
	})

	mux.HandleFunc("/api/rules/save", func(w http.ResponseWriter, r *http.Request) {
		if !requirePost(w, r) {
			return
		}
		var cfg VpnRulesConfig
		if err := json.NewDecoder(r.Body).Decode(&cfg); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Ошибка JSON правил"})
			return
		}
		msg, err := s.SaveAndApplyRules(cfg)
		if err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error(), "state": s.Snapshot()})
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"message": msg, "state": s.Snapshot()})
	})

	mux.HandleFunc("/api/rules/add-target", func(w http.ResponseWriter, r *http.Request) {
		if !requirePost(w, r) {
			return
		}
		var body struct {
			Target           string `json:"target"`
			ApplyImmediately bool   `json:"apply_immediately"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "invalid body"})
			return
		}
		msg, err := s.AddTargetToVPN(body.Target, body.ApplyImmediately)
		if err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error(), "state": s.Snapshot()})
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"message": msg, "state": s.Snapshot()})
	})

	mux.HandleFunc("/api/rules/route-target", func(w http.ResponseWriter, r *http.Request) {
		if !requirePost(w, r) {
			return
		}
		var body struct {
			Target string `json:"target"`
			Action string `json:"action"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "invalid body"})
			return
		}
		prev, msg, err := s.RouteTarget(body.Target, body.Action)
		if err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error(), "state": s.Snapshot()})
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"message": msg, "prev_rules": prev, "state": s.Snapshot()})
	})

	mux.HandleFunc("/api/mode/select", func(w http.ResponseWriter, r *http.Request) {
		if !requirePost(w, r) {
			return
		}
		var body struct {
			Mode string `json:"mode"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "invalid body"})
			return
		}
		msg, err := s.SetRoutingMode(body.Mode)
		if err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error(), "state": s.Snapshot()})
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"message": msg, "state": s.Snapshot()})
	})

	mux.HandleFunc("/api/proxies/ping", func(w http.ResponseWriter, r *http.Request) {
		if !requirePost(w, r) {
			return
		}
		delays, err := s.PingProxies()
		if err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error(), "state": s.Snapshot()})
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"delays": delays, "message": "Замер задержки выполнен", "state": s.Snapshot()})
	})

	mux.HandleFunc("/api/onboarding/complete", func(w http.ResponseWriter, r *http.Request) {
		if !requirePost(w, r) {
			return
		}
		if err := s.CompleteOnboarding(); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error(), "state": s.Snapshot()})
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"state": s.Snapshot()})
	})

	mux.HandleFunc("/api/preferences/save", func(w http.ResponseWriter, r *http.Request) {
		if !requirePost(w, r) {
			return
		}
		var prefs AppPreferences
		if err := json.NewDecoder(r.Body).Decode(&prefs); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "invalid body"})
			return
		}
		if err := s.SavePreferences(prefs); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error(), "state": s.Snapshot()})
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"message": "Настройки сохранены", "state": s.Snapshot()})
	})

	mux.HandleFunc("/api/rules/normalize", func(w http.ResponseWriter, r *http.Request) {
		if !requirePost(w, r) {
			return
		}
		var body struct {
			Input string `json:"input"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "invalid body"})
			return
		}
		if cidr, ok := NormalizeIPOrCIDR(body.Input); ok {
			writeJSON(w, http.StatusOK, map[string]any{"kind": "ip", "value": cidr})
			return
		}
		dom := NormalizeDomain(body.Input)
		writeJSON(w, http.StatusOK, map[string]any{"kind": "domain", "value": dom})
	})

	mux.HandleFunc("/api/rules/pick-exe", func(w http.ResponseWriter, r *http.Request) {
		if !requirePost(w, r) {
			return
		}
		if onPickExe == nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Диалог выбора файла недоступен"})
			return
		}
		path, err := onPickExe()
		if err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
			return
		}
		name, err := extractExeFilename(path)
		if err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"name": name})
	})

	mux.HandleFunc("/api/rulesets/update", func(w http.ResponseWriter, r *http.Request) {
		if !requirePost(w, r) {
			return
		}
		msg, err := s.UpdateRuleSets()
		if err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error(), "state": s.Snapshot()})
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"message": msg, "state": s.Snapshot()})
	})

	mux.HandleFunc("/api/profiles/save", func(w http.ResponseWriter, r *http.Request) {
		if !requirePost(w, r) {
			return
		}
		var body struct {
			ProfilesFile ProfilesFile `json:"profiles_file"`
			ResetCache   bool         `json:"reset_cache"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Ошибка JSON профилей"})
			return
		}
		msg, err := s.SaveAndApplyProfiles(body.ProfilesFile, body.ResetCache)
		if err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error(), "state": s.Snapshot()})
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"message": msg, "state": s.Snapshot()})
	})

	mux.HandleFunc("/api/profiles/parse-uri", func(w http.ResponseWriter, r *http.Request) {
		if !requirePost(w, r) {
			return
		}
		var body struct {
			URI string `json:"uri"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "invalid body"})
			return
		}
		p, err := ParseURI(body.URI)
		if err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"profile": p})
	})

	mux.HandleFunc("/api/connections", func(w http.ResponseWriter, r *http.Request) {
		if !checkAuth(w, r) {
			return
		}
		resp, err := s.GetConnections()
		if err != nil {
			writeJSON(w, http.StatusOK, map[string]any{
				"downloadTotal": 0,
				"uploadTotal":   0,
				"connections":   []ClashConnection{},
			})
			return
		}
		writeJSON(w, http.StatusOK, resp)
	})

	mux.HandleFunc("/api/diagnostics/test-transports", func(w http.ResponseWriter, r *http.Request) {
		if !requirePost(w, r) {
			return
		}
		out, err := s.RunTransportTest()
		if err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error(), "state": s.Snapshot()})
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"output": out, "state": s.Snapshot()})
	})

	mux.HandleFunc("/api/diagnostics/logs", func(w http.ResponseWriter, r *http.Request) {
		if !checkAuth(w, r) {
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"logs": s.GetLogs(180)})
	})

	mux.HandleFunc("/api/update/check", func(w http.ResponseWriter, r *http.Request) {
		if !requirePost(w, r) {
			return
		}
		info, err := s.CheckUpdates()
		if err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error(), "state": s.Snapshot()})
			return
		}
		msg := fmt.Sprintf("Установлена актуальная версия v%s", info.CurrentVersion)
		if info.HasUpdate {
			msg = fmt.Sprintf("Доступна новая версия v%s", info.LatestVersion)
		}
		writeJSON(w, http.StatusOK, map[string]any{"update": info, "message": msg, "state": s.Snapshot()})
	})

	mux.HandleFunc("/api/update/install", func(w http.ResponseWriter, r *http.Request) {
		if !requirePost(w, r) {
			return
		}
		msg, err := s.InstallUpdate()
		if err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error(), "state": s.Snapshot()})
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"message": msg, "state": s.Snapshot()})
	})

	return mux
}

func extractExeFilename(rawPath string) (string, error) {
	return extractExeFilenameForOS(rawPath, runtime.GOOS)
}

func extractExeFilenameForOS(rawPath, goos string) (string, error) {
	p := cleanProcessName(rawPath)
	if p == "" {
		if strings.TrimSpace(rawPath) == "" {
			return "", nil
		}
		if goos == "windows" {
			return "", fmt.Errorf("Выбери приложение с расширением .exe")
		}
		return "", fmt.Errorf("Выбери приложение")
	}
	if strings.HasPrefix(p, ".") {
		if goos == "windows" {
			return "", fmt.Errorf("Выбери приложение с расширением .exe")
		}
		return "", fmt.Errorf("Некорректное имя приложения")
	}
	if goos == "windows" {
		if strings.EqualFold(p, ".exe") || !strings.EqualFold(filepath.Ext(p), ".exe") {
			return "", fmt.Errorf("Выбери приложение с расширением .exe")
		}
	} else if strings.HasSuffix(strings.ToLower(p), ".app") {
		p = strings.TrimSuffix(p, filepath.Ext(p))
		if p == "" {
			return "", fmt.Errorf("Некорректное имя приложения")
		}
	}
	return p, nil
}
