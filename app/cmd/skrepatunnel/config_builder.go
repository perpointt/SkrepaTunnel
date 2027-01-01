package main

import (
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
)

var (
	domainRuleSetTags   = map[string]bool{}
	allKnownRuleSetTags = map[string]bool{}
)

func init() {
	for _, rs := range RuleSetCatalog {
		allKnownRuleSetTags[rs.ID] = true
		if rs.IsDomain {
			domainRuleSetTags[rs.ID] = true
		}
	}
}

type AppPaths struct {
	ExeDir            string
	ResourcesDir      string
	AppBundle         string
	DataDir           string
	Singbox           string
	WintunDLL         string
	ClientCfgOverride string
	TestCfgOverride   string
	CacheDBOverride   string
}

func ResolvePaths(overrideDataDir string) AppPaths {
	exePath, err := os.Executable()
	exeDir := "."
	if err == nil {
		if resolved, err2 := filepath.EvalSymlinks(exePath); err2 == nil {
			exePath = resolved
		}
		exeDir = filepath.Dir(exePath)
	}

	resourcesDir := exeDir
	appBundle := ""

	switch runtime.GOOS {
	case "darwin":
		// Inside SkrepaTunnel.app/Contents/MacOS/SkrepaTunnel
		if filepath.Base(exeDir) == "MacOS" && filepath.Base(filepath.Dir(exeDir)) == "Contents" {
			contentsDir := filepath.Dir(exeDir)
			resourcesDir = filepath.Join(contentsDir, "Resources")
			appBundle = filepath.Dir(contentsDir)
		}
	case "linux":
		if _, err := os.Stat(filepath.Join(exeDir, "rulesets")); err != nil {
			if _, err2 := os.Stat("/usr/lib/skrepatunnel/rulesets"); err2 == nil {
				resourcesDir = "/usr/lib/skrepatunnel"
			}
		}
	}

	dataDir := strings.TrimSpace(overrideDataDir)
	if dataDir == "" {
		dataDir = strings.TrimSpace(os.Getenv("SKREPA_DATA_DIR"))
	}
	if dataDir == "" {
		home, homeErr := os.UserHomeDir()
		switch runtime.GOOS {
		case "windows":
			if appData := os.Getenv("APPDATA"); appData != "" {
				dataDir = filepath.Join(appData, "SkrepaTunnel")
			} else if homeErr == nil {
				dataDir = filepath.Join(home, ".skrepatunnel")
			} else {
				dataDir = filepath.Join(exeDir, "data")
			}
		case "darwin":
			if homeErr == nil {
				dataDir = filepath.Join(home, "Library", "Application Support", "SkrepaTunnel")
			} else {
				dataDir = filepath.Join(exeDir, "data")
			}
		default:
			if xdg := strings.TrimSpace(os.Getenv("XDG_CONFIG_HOME")); xdg != "" {
				dataDir = filepath.Join(xdg, "skrepatunnel")
			} else if homeErr == nil {
				dataDir = filepath.Join(home, ".config", "skrepatunnel")
			} else {
				dataDir = filepath.Join(exeDir, "data")
			}
		}
	}

	var singbox string
	var wintun string
	switch runtime.GOOS {
	case "windows":
		singbox = filepath.Join(exeDir, "bin", "sing-box.exe")
		if _, err := os.Stat(singbox); err != nil {
			alt := filepath.Join(exeDir, "sing-box.exe")
			if _, err2 := os.Stat(alt); err2 == nil {
				singbox = alt
			}
		}
		wintun = filepath.Join(filepath.Dir(singbox), "wintun.dll")
	case "darwin":
		candidates := []string{
			"/usr/local/libexec/skrepa-singbox",
			filepath.Join(resourcesDir, "bin", "sing-box"),
			"/opt/homebrew/bin/sing-box",
			"/usr/local/bin/sing-box",
		}
		for _, c := range candidates {
			if info, err := os.Stat(c); err == nil && !info.IsDir() {
				singbox = c
				break
			}
		}
		if singbox == "" {
			if found, err := exec.LookPath("sing-box"); err == nil {
				singbox = found
			} else {
				singbox = filepath.Join(resourcesDir, "bin", "sing-box")
			}
		}
	default:
		candidates := []string{
			"/usr/libexec/skrepatunnel/sing-box",
			filepath.Join(resourcesDir, "bin", "sing-box"),
			filepath.Join(exeDir, "bin", "sing-box"),
			"/usr/lib/skrepatunnel/bin/sing-box",
		}
		for _, c := range candidates {
			if info, err := os.Stat(c); err == nil && !info.IsDir() {
				singbox = c
				break
			}
		}
		if singbox == "" {
			if found, err := exec.LookPath("sing-box"); err == nil {
				singbox = found
			} else {
				singbox = filepath.Join(resourcesDir, "bin", "sing-box")
			}
		}
	}

	return AppPaths{
		ExeDir:       exeDir,
		ResourcesDir: resourcesDir,
		AppBundle:    appBundle,
		DataDir:      dataDir,
		Singbox:      singbox,
		WintunDLL:    wintun,
	}
}

func (p AppPaths) RulesPath() string    { return filepath.Join(p.DataDir, "vpn-rules.json") }
func (p AppPaths) SecretsDir() string   { return filepath.Join(p.DataDir, "secrets") }
func (p AppPaths) ProfilesPath() string { return filepath.Join(p.DataDir, "secrets", "profiles.json") }
func (p AppPaths) SecretsPath() string  { return filepath.Join(p.DataDir, "secrets", "server-secrets.json") }
func (p AppPaths) ClientCfgPath() string {
	if p.ClientCfgOverride != "" {
		return p.ClientCfgOverride
	}
	return filepath.Join(p.DataDir, "secrets", "client-config.json")
}
func (p AppPaths) TestCfgPath() string {
	if p.TestCfgOverride != "" {
		return p.TestCfgOverride
	}
	return filepath.Join(p.DataDir, "secrets", "client-socks-test.json")
}
func (p AppPaths) RulesetsDir() string { return filepath.Join(p.DataDir, "rulesets") }
func (p AppPaths) CacheDir() string    { return filepath.Join(p.DataDir, "cache") }
func (p AppPaths) CacheDBPath() string {
	if p.CacheDBOverride != "" {
		return p.CacheDBOverride
	}
	return filepath.Join(p.DataDir, "cache", "sing-box-cache.db")
}
func (p AppPaths) LogsDir() string     { return filepath.Join(p.DataDir, "logs") }
func (p AppPaths) LogFilePath() string { return filepath.Join(p.DataDir, "logs", "sing-box.log") }
func (p AppPaths) KSStatePath() string     { return filepath.Join(p.DataDir, "killswitch-state.json") }
func (p AppPaths) PreferencesPath() string { return filepath.Join(p.DataDir, "app-preferences.json") }
func (p AppPaths) BundledDir() string {
	if p.ResourcesDir != "" {
		return p.ResourcesDir
	}
	return p.ExeDir
}

func RandomHex(byteCount int) string {
	b := make([]byte, byteCount)
	_, _ = rand.Read(b)
	return hex.EncodeToString(b)
}

func DefaultRulesForOS() VpnRulesConfig {
	allSets := make([]string, 0, len(RuleSetCatalog))
	for _, rs := range RuleSetCatalog {
		allSets = append(allSets, rs.ID)
	}
	defaultProc := "Telegram.exe"
	switch runtime.GOOS {
	case "darwin":
		defaultProc = "Telegram"
	case "linux":
		defaultProc = "telegram-desktop"
	}
	return VpnRulesConfig{
		Comment:     "Редактируемый список правил маршрутизации SkrepaTunnel (поддерживает режимы selective и global).",
		RoutingMode: RoutingModeSelective,
		VpnDomains:  []string{},
		VpnDomainSuffixes: []string{
			"openai.com", "chatgpt.com", "oaistatic.com", "oaiusercontent.com",
			"anthropic.com", "claude.ai", "claude.com",
			"gemini.google.com", "aistudio.google.com", "generativelanguage.googleapis.com",
			"deepmind.google", "googleapis.com", "gstatic.com", "antigravity.google",
			"github.com", "githubusercontent.com", "githubassets.com", "github.io",
			"youtube.com", "youtu.be", "googlevideo.com", "ytimg.com", "ggpht.com",
			"reddit.com", "redd.it", "redditstatic.com", "redditmedia.com",
			"t.me", "telegram.org", "telegram.me",
			"x.com", "twitter.com", "twimg.com",
			"instagram.com", "cdninstagram.com",
			"discord.com", "discord.gg", "discordapp.com", "discordapp.net",
			"ifconfig.co", "ipify.org", "ipinfo.io", "ip-api.com", "cleanip.io", "dnsleak.dev",
			"speedtest.net", "ooklaserver.net", "speedtestcustom.com", "speed.cloudflare.com",
			"fast.com", "nflxvideo.net",
		},
		VpnDomainKeywords: []string{"speedtest"},
		VpnIpCidrs: []string{
			"91.108.4.0/22", "91.108.8.0/22", "91.108.12.0/22",
			"91.108.16.0/22", "91.108.20.0/22", "91.108.56.0/22", "149.154.160.0/20",
		},
		VpnProcessNames:      []string{defaultProc},
		DirectDomainSuffixes: []string{},
		DirectIpCidrs:        []string{},
		EnabledRuleSets:      allSets,
		GlobalBypass: GlobalBypassConfig{
			BypassDomains:        []string{},
			BypassDomainSuffixes: []string{},
			BypassDomainKeywords: []string{},
			BypassIpCidrs:        []string{},
			BypassProcessNames:   []string{},
			BypassRuleSets:       []string{},
		},
	}
}

// DefaultWindowsRules is kept as an alias for tests.
func DefaultWindowsRules() VpnRulesConfig {
	return DefaultRulesForOS()
}

func BootstrapDataDirectory(paths AppPaths) error {
	for _, dir := range []string{paths.DataDir, paths.SecretsDir(), paths.RulesetsDir(), paths.CacheDir(), paths.LogsDir()} {
		if err := os.MkdirAll(dir, 0o700); err != nil {
			return err
		}
	}

	// 1. Starter vpn-rules.json
	if _, err := os.Stat(paths.RulesPath()); os.IsNotExist(err) {
		bundled := filepath.Join(paths.BundledDir(), "defaults", "vpn-rules.json")
		if _, err2 := os.Stat(bundled); err2 == nil {
			_ = copyFile(bundled, paths.RulesPath())
		} else {
			_ = writeJSONAtomic(paths.RulesPath(), DefaultRulesForOS(), 0o644)
		}
	}

	// 2. Copy bundled .srs files if missing
	bundledRulesets := filepath.Join(paths.BundledDir(), "rulesets")
	if entries, err := os.ReadDir(bundledRulesets); err == nil {
		for _, e := range entries {
			if e.IsDir() || !strings.HasSuffix(strings.ToLower(e.Name()), ".srs") {
				continue
			}
			dst := filepath.Join(paths.RulesetsDir(), e.Name())
			if _, err := os.Stat(dst); os.IsNotExist(err) {
				_ = copyFile(filepath.Join(bundledRulesets, e.Name()), dst)
			}
		}
	}

	// 3. Auto-generated clash_secret
	if _, err := os.Stat(paths.SecretsPath()); os.IsNotExist(err) {
		sec := map[string]string{"clash_secret": RandomHex(24)}
		_ = writeJSONAtomic(paths.SecretsPath(), sec, 0o600)
	}

	// 4. Empty profiles.json (zero hardcoded personal servers)
	if _, err := os.Stat(paths.ProfilesPath()); os.IsNotExist(err) {
		empty := ProfilesFile{DefaultProfileID: "", Profiles: []ServerProfile{}}
		_ = writeJSONAtomic(paths.ProfilesPath(), empty, 0o600)
	}

	return nil
}

// MigrateStrayIPs moves any bare IP/CIDR entries from domain lists into vpn_ip_cidrs / direct_ip_cidrs.
func MigrateStrayIPs(cfg *VpnRulesConfig) bool {
	cfg.EnsureNonNil()
	changed := false

	keptVpnSuffixes := make([]string, 0, len(cfg.VpnDomainSuffixes))
	for _, entry := range cfg.VpnDomainSuffixes {
		if cidr, ok := NormalizeIPOrCIDR(entry); ok {
			if !containsString(cfg.VpnIpCidrs, cidr) {
				cfg.VpnIpCidrs = append([]string{cidr}, cfg.VpnIpCidrs...)
			}
			changed = true
		} else {
			keptVpnSuffixes = append(keptVpnSuffixes, entry)
		}
	}
	cfg.VpnDomainSuffixes = keptVpnSuffixes

	keptVpnDomains := make([]string, 0, len(cfg.VpnDomains))
	for _, entry := range cfg.VpnDomains {
		if cidr, ok := NormalizeIPOrCIDR(entry); ok {
			if !containsString(cfg.VpnIpCidrs, cidr) {
				cfg.VpnIpCidrs = append([]string{cidr}, cfg.VpnIpCidrs...)
			}
			changed = true
		} else {
			keptVpnDomains = append(keptVpnDomains, entry)
		}
	}
	cfg.VpnDomains = keptVpnDomains

	keptDirectSuffixes := make([]string, 0, len(cfg.DirectDomainSuffixes))
	for _, entry := range cfg.DirectDomainSuffixes {
		if cidr, ok := NormalizeIPOrCIDR(entry); ok {
			if !containsString(cfg.DirectIpCidrs, cidr) {
				cfg.DirectIpCidrs = append([]string{cidr}, cfg.DirectIpCidrs...)
			}
			changed = true
		} else {
			keptDirectSuffixes = append(keptDirectSuffixes, entry)
		}
	}
	cfg.DirectDomainSuffixes = keptDirectSuffixes

	if normalized, normChanged := normalizeProcessNames(cfg.VpnProcessNames); normChanged {
		cfg.VpnProcessNames = normalized
		changed = true
	}

	// Global mode bypass migration
	keptBypassSuffixes := make([]string, 0, len(cfg.GlobalBypass.BypassDomainSuffixes))
	for _, entry := range cfg.GlobalBypass.BypassDomainSuffixes {
		if cidr, ok := NormalizeIPOrCIDR(entry); ok {
			if !containsString(cfg.GlobalBypass.BypassIpCidrs, cidr) {
				cfg.GlobalBypass.BypassIpCidrs = append([]string{cidr}, cfg.GlobalBypass.BypassIpCidrs...)
			}
			changed = true
		} else {
			keptBypassSuffixes = append(keptBypassSuffixes, entry)
		}
	}
	cfg.GlobalBypass.BypassDomainSuffixes = keptBypassSuffixes

	keptBypassDomains := make([]string, 0, len(cfg.GlobalBypass.BypassDomains))
	for _, entry := range cfg.GlobalBypass.BypassDomains {
		if cidr, ok := NormalizeIPOrCIDR(entry); ok {
			if !containsString(cfg.GlobalBypass.BypassIpCidrs, cidr) {
				cfg.GlobalBypass.BypassIpCidrs = append([]string{cidr}, cfg.GlobalBypass.BypassIpCidrs...)
			}
			changed = true
		} else {
			keptBypassDomains = append(keptBypassDomains, entry)
		}
	}
	cfg.GlobalBypass.BypassDomains = keptBypassDomains

	if normalized, normChanged := normalizeProcessNames(cfg.GlobalBypass.BypassProcessNames); normChanged {
		cfg.GlobalBypass.BypassProcessNames = normalized
		changed = true
	}

	return changed
}

func cleanProcessName(raw string) string {
	name := strings.TrimSpace(raw)
	name = strings.TrimSpace(strings.Trim(name, `"'`))
	if idx := strings.LastIndexAny(name, `\/`); idx >= 0 {
		name = strings.TrimSpace(name[idx+1:])
	}
	return name
}

func normalizeProcessNames(entries []string) ([]string, bool) {
	out := make([]string, 0, len(entries))
	seen := make(map[string]bool, len(entries))
	changed := false
	for _, raw := range entries {
		name := cleanProcessName(raw)
		if name == "" {
			changed = true
			continue
		}
		key := strings.ToLower(name)
		if seen[key] {
			changed = true
			continue
		}
		if name != raw {
			changed = true
		}
		seen[key] = true
		out = append(out, name)
	}
	return out, changed
}

// BuildConfigs generates validated sing-box 1.14 client-config.json and client-socks-test.json.
func BuildConfigs(paths AppPaths, directDNSIP string, singboxBin string) (profilesCount int, ruleSetsCount int, err error) {
	if singboxBin == "" {
		singboxBin = paths.Singbox
	}

	profilesBytes, err := os.ReadFile(paths.ProfilesPath())
	if err != nil {
		return 0, 0, fmt.Errorf("не удалось прочитать profiles.json: %w", err)
	}
	var pf ProfilesFile
	if err := json.Unmarshal(profilesBytes, &pf); err != nil {
		return 0, 0, fmt.Errorf("ошибка формата profiles.json: %w", err)
	}
	pf.EnsureNonNil()

	rulesBytes, err := os.ReadFile(paths.RulesPath())
	if err != nil {
		return 0, 0, fmt.Errorf("не удалось прочитать vpn-rules.json: %w", err)
	}
	var rules VpnRulesConfig
	if err := json.Unmarshal(rulesBytes, &rules); err != nil {
		return 0, 0, fmt.Errorf("ошибка формата vpn-rules.json: %w", err)
	}
	rules.EnsureNonNil()

	clashSecret := ""
	if secBytes, err := os.ReadFile(paths.SecretsPath()); err == nil {
		var secObj map[string]any
		if json.Unmarshal(secBytes, &secObj) == nil {
			if s, ok := secObj["clash_secret"].(string); ok {
				clashSecret = s
			}
		}
	}

	enabled := make([]ServerProfile, 0, len(pf.Profiles))
	for _, p := range pf.Profiles {
		if p.Enabled {
			enabled = append(enabled, p)
		}
	}
	if len(enabled) == 0 {
		return 0, 0, fmt.Errorf("Нет включённых серверов. Добавь сервер во вкладке «Серверы».")
	}

	profileObs := make([]map[string]any, 0, len(enabled))
	tags := make([]string, 0, len(enabled))
	for _, p := range enabled {
		ob, err := profileToOutbound(p)
		if err != nil {
			return 0, 0, err
		}
		profileObs = append(profileObs, ob)
		tags = append(tags, p.ID)
	}

	defaultTag := tags[0]
	if containsString(tags, pf.DefaultProfileID) {
		defaultTag = pf.DefaultProfileID
	}

	selectList := make([]string, 0, len(tags)+2)
	selectList = append(selectList, tags...)
	selectList = append(selectList, "proxy-auto", "direct")

	outbounds := []map[string]any{
		{
			"type":      "selector",
			"tag":       "proxy-select",
			"outbounds": selectList,
			"default":   defaultTag,
		},
		{
			"type":      "urltest",
			"tag":       "proxy-auto",
			"outbounds": tags,
			"url":       "https://www.gstatic.com/generate_204",
			"interval":  "2m",
			"tolerance": 120,
		},
	}
	outbounds = append(outbounds, profileObs...)
	outbounds = append(outbounds, map[string]any{"type": "direct", "tag": "direct"})

	// Local .srs rule-sets for active routing mode
	isGlobalMode := rules.EffectiveMode() == RoutingModeGlobal
	activeRuleSetIDs := rules.EnabledRuleSets
	if isGlobalMode {
		activeRuleSetIDs = rules.GlobalBypass.BypassRuleSets
	}

	ruleSets := make([]map[string]any, 0)
	domainSetTags := make([]string, 0)
	allSetTags := make([]string, 0)

	for _, tag := range activeRuleSetIDs {
		if !allKnownRuleSetTags[tag] {
			continue
		}
		localPath := filepath.Join(paths.RulesetsDir(), tag+".srs")
		if _, err := os.Stat(localPath); err == nil {
			ruleSets = append(ruleSets, map[string]any{
				"tag":    tag,
				"type":   "local",
				"format": "binary",
				"path":   localPath,
			})
			allSetTags = append(allSetTags, tag)
			if domainRuleSetTags[tag] {
				domainSetTags = append(domainSetTags, tag)
			}
		}
	}

	dnsRules := []map[string]any{}
	routeRules := []map[string]any{
		{"port": 53, "action": "hijack-dns"},
		{"ip_is_private": true, "outbound": "direct"},
		{"action": "sniff", "timeout": "100ms"},
	}
	dnsFinal := "dns-direct"
	routeFinal := "direct"

	if isGlobalMode {
		// Mode 2: «Исключения без VPN» — all traffic via VPN, exceptions direct.
		dnsFinal = "dns-vpn"
		routeFinal = "proxy-select"

		effBypassDomains := []string{}
		effBypassSuffixes := []string{}
		effBypassIpCidrs := []string{}
		for _, entry := range rules.GlobalBypass.BypassIpCidrs {
			if cidr, ok := NormalizeIPOrCIDR(entry); ok {
				effBypassIpCidrs = appendUnique(effBypassIpCidrs, cidr)
			}
		}
		for _, entry := range rules.GlobalBypass.BypassDomains {
			if cidr, ok := NormalizeIPOrCIDR(entry); ok {
				effBypassIpCidrs = appendUnique(effBypassIpCidrs, cidr)
			} else if dom := NormalizeDomain(entry); dom != "" {
				effBypassDomains = appendUnique(effBypassDomains, dom)
			}
		}
		for _, entry := range rules.GlobalBypass.BypassDomainSuffixes {
			if cidr, ok := NormalizeIPOrCIDR(entry); ok {
				effBypassIpCidrs = appendUnique(effBypassIpCidrs, cidr)
			} else if dom := NormalizeDomain(entry); dom != "" {
				effBypassSuffixes = appendUnique(effBypassSuffixes, dom)
			}
		}
		effBypassProcs, _ := normalizeProcessNames(rules.GlobalBypass.BypassProcessNames)
		bypassKeywords := rules.GlobalBypass.BypassDomainKeywords

		if len(effBypassDomains) > 0 || len(effBypassSuffixes) > 0 || len(bypassKeywords) > 0 {
			dr := map[string]any{"server": "dns-direct"}
			if len(effBypassDomains) > 0 {
				dr["domain"] = effBypassDomains
			}
			if len(effBypassSuffixes) > 0 {
				dr["domain_suffix"] = effBypassSuffixes
			}
			if len(bypassKeywords) > 0 {
				dr["domain_keyword"] = bypassKeywords
			}
			dnsRules = append(dnsRules, dr)
		}
		if len(effBypassProcs) > 0 {
			dnsRules = append(dnsRules, map[string]any{"process_name": effBypassProcs, "server": "dns-direct"})
		}
		if len(domainSetTags) > 0 {
			dnsRules = append(dnsRules, map[string]any{"rule_set": domainSetTags, "server": "dns-direct"})
		}

		// Direct exceptions BEFORE QUIC reject so direct sites keep HTTP/3
		if len(effBypassDomains) > 0 || len(effBypassSuffixes) > 0 || len(bypassKeywords) > 0 {
			rr := map[string]any{"outbound": "direct"}
			if len(effBypassDomains) > 0 {
				rr["domain"] = effBypassDomains
			}
			if len(effBypassSuffixes) > 0 {
				rr["domain_suffix"] = effBypassSuffixes
			}
			if len(bypassKeywords) > 0 {
				rr["domain_keyword"] = bypassKeywords
			}
			routeRules = append(routeRules, rr)
		}
		if len(effBypassIpCidrs) > 0 {
			routeRules = append(routeRules, map[string]any{"ip_cidr": effBypassIpCidrs, "outbound": "direct"})
		}
		if len(effBypassProcs) > 0 {
			routeRules = append(routeRules, map[string]any{"process_name": effBypassProcs, "outbound": "direct"})
		}
		if len(allSetTags) > 0 {
			routeRules = append(routeRules, map[string]any{"rule_set": allSetTags, "outbound": "direct"})
		}
		// Reject QUIC (UDP 443) for remaining VPN traffic
		routeRules = append(routeRules, map[string]any{"network": "udp", "port": 443, "action": "reject"})
	} else {
		// Mode 1: «Исключения через VPN» — all traffic direct, exceptions via VPN.
		effectiveDirectDomains := []string{}
		effectiveDirectIpCidrs := []string{}
		for _, entry := range rules.DirectIpCidrs {
			if cidr, ok := NormalizeIPOrCIDR(entry); ok {
				effectiveDirectIpCidrs = appendUnique(effectiveDirectIpCidrs, cidr)
			}
		}
		for _, entry := range rules.DirectDomainSuffixes {
			if cidr, ok := NormalizeIPOrCIDR(entry); ok {
				effectiveDirectIpCidrs = appendUnique(effectiveDirectIpCidrs, cidr)
			} else if dom := NormalizeDomain(entry); dom != "" {
				effectiveDirectDomains = appendUnique(effectiveDirectDomains, dom)
			}
		}

		effectiveVpnDomains := []string{}
		effectiveVpnDomainSuffixes := []string{}
		effectiveVpnIpCidrs := []string{}
		for _, entry := range rules.VpnIpCidrs {
			if cidr, ok := NormalizeIPOrCIDR(entry); ok {
				effectiveVpnIpCidrs = appendUnique(effectiveVpnIpCidrs, cidr)
			}
		}
		for _, entry := range rules.VpnDomains {
			if cidr, ok := NormalizeIPOrCIDR(entry); ok {
				effectiveVpnIpCidrs = appendUnique(effectiveVpnIpCidrs, cidr)
			} else if dom := NormalizeDomain(entry); dom != "" {
				effectiveVpnDomains = appendUnique(effectiveVpnDomains, dom)
			}
		}
		for _, entry := range rules.VpnDomainSuffixes {
			if cidr, ok := NormalizeIPOrCIDR(entry); ok {
				effectiveVpnIpCidrs = appendUnique(effectiveVpnIpCidrs, cidr)
			} else if dom := NormalizeDomain(entry); dom != "" {
				effectiveVpnDomainSuffixes = appendUnique(effectiveVpnDomainSuffixes, dom)
			}
		}

		effectiveProcs, _ := normalizeProcessNames(rules.VpnProcessNames)

		if len(effectiveDirectDomains) > 0 {
			dnsRules = append(dnsRules, map[string]any{
				"domain_suffix": effectiveDirectDomains,
				"server":        "dns-direct",
			})
		}
		if len(effectiveVpnDomains) > 0 || len(effectiveVpnDomainSuffixes) > 0 || len(rules.VpnDomainKeywords) > 0 {
			r := map[string]any{"server": "dns-vpn"}
			if len(effectiveVpnDomains) > 0 {
				r["domain"] = effectiveVpnDomains
			}
			if len(effectiveVpnDomainSuffixes) > 0 {
				r["domain_suffix"] = effectiveVpnDomainSuffixes
			}
			if len(rules.VpnDomainKeywords) > 0 {
				r["domain_keyword"] = rules.VpnDomainKeywords
			}
			dnsRules = append(dnsRules, r)
		}
		if len(effectiveProcs) > 0 {
			dnsRules = append(dnsRules, map[string]any{
				"process_name": effectiveProcs,
				"server":       "dns-vpn",
			})
		}
		if len(domainSetTags) > 0 {
			dnsRules = append(dnsRules, map[string]any{
				"rule_set": domainSetTags,
				"server":   "dns-vpn",
			})
		}

		if len(effectiveDirectDomains) > 0 {
			routeRules = append(routeRules, map[string]any{"domain_suffix": effectiveDirectDomains, "outbound": "direct"})
		}
		if len(effectiveDirectIpCidrs) > 0 {
			routeRules = append(routeRules, map[string]any{"ip_cidr": effectiveDirectIpCidrs, "outbound": "direct"})
		}

		// Reject QUIC (UDP 443) only for VPN-targeted traffic so direct sites retain HTTP/3
		if len(effectiveVpnDomains) > 0 || len(effectiveVpnDomainSuffixes) > 0 || len(rules.VpnDomainKeywords) > 0 {
			q := map[string]any{"network": "udp", "port": 443, "action": "reject"}
			if len(effectiveVpnDomains) > 0 {
				q["domain"] = effectiveVpnDomains
			}
			if len(effectiveVpnDomainSuffixes) > 0 {
				q["domain_suffix"] = effectiveVpnDomainSuffixes
			}
			if len(rules.VpnDomainKeywords) > 0 {
				q["domain_keyword"] = rules.VpnDomainKeywords
			}
			routeRules = append(routeRules, q)
		}
		if len(effectiveVpnIpCidrs) > 0 {
			routeRules = append(routeRules, map[string]any{"network": "udp", "port": 443, "ip_cidr": effectiveVpnIpCidrs, "action": "reject"})
		}
		if len(effectiveProcs) > 0 {
			routeRules = append(routeRules, map[string]any{"network": "udp", "port": 443, "process_name": effectiveProcs, "action": "reject"})
		}
		if len(allSetTags) > 0 {
			routeRules = append(routeRules, map[string]any{"network": "udp", "port": 443, "rule_set": allSetTags, "action": "reject"})
		}

		if len(effectiveVpnDomains) > 0 || len(effectiveVpnDomainSuffixes) > 0 || len(rules.VpnDomainKeywords) > 0 {
			m := map[string]any{"outbound": "proxy-select"}
			if len(effectiveVpnDomains) > 0 {
				m["domain"] = effectiveVpnDomains
			}
			if len(effectiveVpnDomainSuffixes) > 0 {
				m["domain_suffix"] = effectiveVpnDomainSuffixes
			}
			if len(rules.VpnDomainKeywords) > 0 {
				m["domain_keyword"] = rules.VpnDomainKeywords
			}
			routeRules = append(routeRules, m)
		}
		if len(effectiveVpnIpCidrs) > 0 {
			routeRules = append(routeRules, map[string]any{"ip_cidr": effectiveVpnIpCidrs, "outbound": "proxy-select"})
		}
		if len(effectiveProcs) > 0 {
			routeRules = append(routeRules, map[string]any{"process_name": effectiveProcs, "outbound": "proxy-select"})
		}
		if len(allSetTags) > 0 {
			routeRules = append(routeRules, map[string]any{"rule_set": allSetTags, "outbound": "proxy-select"})
		}
	}

	var directDNSServer map[string]any
	if ip := strings.TrimSpace(directDNSIP); ip != "" {
		directDNSServer = map[string]any{"tag": "dns-direct", "type": "udp", "server": ip}
	} else {
		directDNSServer = map[string]any{"tag": "dns-direct", "type": "dhcp"}
	}

	clientCfg := map[string]any{
		"log": map[string]any{"level": "warn", "timestamp": true},
		"experimental": map[string]any{
			"clash_api": map[string]any{
				"external_controller": "127.0.0.1:9090",
				"secret":              clashSecret,
			},
			"cache_file": map[string]any{
				"enabled": true,
				"path":    paths.CacheDBPath(),
			},
		},
		"dns": map[string]any{
			"servers": []map[string]any{
				directDNSServer,
				{"tag": "dns-vpn", "type": "udp", "server": "1.1.1.1", "detour": "proxy-select"},
			},
			"rules":    dnsRules,
			"final":    dnsFinal,
			"strategy": "ipv4_only",
		},
		"inbounds": []map[string]any{
			tunInboundForOS(),
		},
		"outbounds": outbounds,
		"route": map[string]any{
			"rule_set":                ruleSets,
			"rules":                   routeRules,
			"final":                   routeFinal,
			"auto_detect_interface":   true,
			"default_domain_resolver": "dns-direct",
		},
	}

	// Non-TUN local SOCKS5 test config for up to first 6 profiles
	maxTest := len(tags)
	if maxTest > 6 {
		maxTest = 6
	}
	testInbounds := make([]map[string]any, 0, maxTest)
	testRules := make([]map[string]any, 0, maxTest)
	for idx := 0; idx < maxTest; idx++ {
		inTag := fmt.Sprintf("test-%d", idx)
		testInbounds = append(testInbounds, map[string]any{
			"type":        "socks",
			"tag":         inTag,
			"listen":      "127.0.0.1",
			"listen_port": 10891 + idx,
		})
		testRules = append(testRules, map[string]any{
			"inbound":  []string{inTag},
			"outbound": tags[idx],
		})
	}

	testCfg := map[string]any{
		"log": map[string]any{"level": "warn", "timestamp": true},
		"dns": map[string]any{
			"servers":  []map[string]any{{"tag": "dns-direct", "type": "local"}},
			"final":    "dns-direct",
			"strategy": "ipv4_only",
		},
		"inbounds":  testInbounds,
		"outbounds": outbounds,
		"route": map[string]any{
			"rules":                   testRules,
			"final":                   "direct",
			"default_domain_resolver": "dns-direct",
		},
	}

	if err := writeJSONAtomic(paths.ClientCfgPath(), clientCfg, 0o600); err != nil {
		return 0, 0, err
	}
	if err := writeJSONAtomic(paths.TestCfgPath(), testCfg, 0o600); err != nil {
		return 0, 0, err
	}

	// Validate both configs with sing-box check if binary is present
	if singboxBin != "" {
		if info, err := os.Stat(singboxBin); err == nil && !info.IsDir() {
			for _, item := range []struct {
				label string
				path  string
			}{
				{"client-config.json", paths.ClientCfgPath()},
				{"client-socks-test.json", paths.TestCfgPath()},
			} {
				cmd := exec.Command(singboxBin, "check", "-c", item.path)
				hideCmdWindow(cmd)
				out, err := cmd.CombinedOutput()
				if err != nil {
					return 0, 0, fmt.Errorf("Ошибка проверки %s: %s", item.label, strings.TrimSpace(string(out)))
				}
			}
		}
	}

	return len(tags), len(ruleSets), nil
}

// BuildTestConfigOnly generates and validates only client-socks-test.json without touching client-config.json.
func BuildTestConfigOnly(paths AppPaths, singboxBin string) (int, error) {
	if singboxBin == "" {
		singboxBin = paths.Singbox
	}

	profilesBytes, err := os.ReadFile(paths.ProfilesPath())
	if err != nil {
		return 0, fmt.Errorf("не удалось прочитать profiles.json: %w", err)
	}
	var pf ProfilesFile
	if err := json.Unmarshal(profilesBytes, &pf); err != nil {
		return 0, fmt.Errorf("ошибка формата profiles.json: %w", err)
	}
	pf.EnsureNonNil()

	enabled := make([]ServerProfile, 0, len(pf.Profiles))
	for _, p := range pf.Profiles {
		if p.Enabled {
			enabled = append(enabled, p)
		}
	}
	if len(enabled) == 0 {
		return 0, fmt.Errorf("Нет включённых серверов. Добавь сервер во вкладке «Серверы».")
	}

	profileObs := make([]map[string]any, 0, len(enabled))
	tags := make([]string, 0, len(enabled))
	for _, p := range enabled {
		ob, err := profileToOutbound(p)
		if err != nil {
			return 0, err
		}
		profileObs = append(profileObs, ob)
		tags = append(tags, p.ID)
	}

	outbounds := append(profileObs, map[string]any{"type": "direct", "tag": "direct"})
	maxTest := len(tags)
	if maxTest > 6 {
		maxTest = 6
	}
	testInbounds := make([]map[string]any, 0, maxTest)
	testRules := make([]map[string]any, 0, maxTest)
	for idx := 0; idx < maxTest; idx++ {
		inTag := fmt.Sprintf("test-%d", idx)
		testInbounds = append(testInbounds, map[string]any{
			"type":        "socks",
			"tag":         inTag,
			"listen":      "127.0.0.1",
			"listen_port": 10891 + idx,
		})
		testRules = append(testRules, map[string]any{
			"inbound":  []string{inTag},
			"outbound": tags[idx],
		})
	}

	testCfg := map[string]any{
		"log": map[string]any{"level": "warn", "timestamp": true},
		"dns": map[string]any{
			"servers":  []map[string]any{{"tag": "dns-direct", "type": "local"}},
			"final":    "dns-direct",
			"strategy": "ipv4_only",
		},
		"inbounds":  testInbounds,
		"outbounds": outbounds,
		"route": map[string]any{
			"rules":                   testRules,
			"final":                   "direct",
			"default_domain_resolver": "dns-direct",
		},
	}

	if err := writeJSONAtomic(paths.TestCfgPath(), testCfg, 0o600); err != nil {
		return 0, err
	}

	if singboxBin != "" {
		if info, err := os.Stat(singboxBin); err == nil && !info.IsDir() {
			cmd := exec.Command(singboxBin, "check", "-c", paths.TestCfgPath())
			hideCmdWindow(cmd)
			out, err := cmd.CombinedOutput()
			if err != nil {
				return 0, fmt.Errorf("Ошибка проверки client-socks-test.json: %s", strings.TrimSpace(string(out)))
			}
		}
	}
	return maxTest, nil
}

func profileToOutbound(p ServerProfile) (map[string]any, error) {
	fp := p.Fingerprint
	if fp == "" {
		fp = "chrome"
	}
	sni := p.SNI
	if sni == "" {
		sni = p.Server
	}
	port := p.ServerPort
	if port <= 0 {
		port = 443
	}

	switch p.Protocol {
	case "hysteria2":
		ob := map[string]any{
			"type":     "hysteria2",
			"tag":      p.ID,
			"server":   p.Server,
			"password": p.Password,
			"tls": map[string]any{
				"enabled":     true,
				"server_name": sni,
			},
		}
		ports := strings.TrimSpace(p.ServerPorts)
		if ports != "" {
			ob["server_ports"] = []string{ports}
			hop := strings.TrimSpace(p.HopInterval)
			if hop == "" {
				hop = "30s"
			}
			ob["hop_interval"] = hop
		} else {
			ob["server_port"] = port
		}
		if p.UpMbps > 0 {
			ob["up_mbps"] = p.UpMbps
		}
		if p.DownMbps > 0 {
			ob["down_mbps"] = p.DownMbps
		}
		if obfs := strings.TrimSpace(p.ObfsPassword); obfs != "" {
			ob["obfs"] = map[string]any{
				"type":     "salamander",
				"password": obfs,
			}
		}
		return ob, nil

	case "anytls":
		return map[string]any{
			"type":                        "anytls",
			"tag":                         p.ID,
			"server":                      p.Server,
			"server_port":                 port,
			"password":                    p.Password,
			"idle_session_check_interval": "30s",
			"idle_session_timeout":        "30s",
			"min_idle_session":            3,
			"tls": map[string]any{
				"enabled":     true,
				"server_name": sni,
				"utls": map[string]any{
					"enabled":     true,
					"fingerprint": fp,
				},
			},
		}, nil

	case "vless_httpupgrade":
		pathVal := p.Path
		if pathVal == "" {
			pathVal = "/"
		}
		transportHost := strings.TrimSpace(p.TransportHost)
		if transportHost == "" {
			transportHost = sni
		}
		return map[string]any{
			"type":        "vless",
			"tag":         p.ID,
			"server":      p.Server,
			"server_port": port,
			"uuid":        p.UUID,
			"transport": map[string]any{
				"type": "httpupgrade",
				"host": transportHost,
				"path": pathVal,
			},
			"tls": map[string]any{
				"enabled":     true,
				"server_name": sni,
				"alpn":        []string{"http/1.1"},
				"utls": map[string]any{
					"enabled":     true,
					"fingerprint": fp,
				},
			},
		}, nil

	case "vless_reality":
		return map[string]any{
			"type":        "vless",
			"tag":         p.ID,
			"server":      p.Server,
			"server_port": port,
			"uuid":        p.UUID,
			"flow":        "xtls-rprx-vision",
			"tls": map[string]any{
				"enabled":     true,
				"server_name": sni,
				"utls": map[string]any{
					"enabled":     true,
					"fingerprint": fp,
				},
				"reality": map[string]any{
					"enabled":    true,
					"public_key": p.RealityPublicKey,
					"short_id":   p.RealityShortID,
				},
			},
		}, nil

	default:
		return nil, fmt.Errorf("Неподдерживаемый протокол: %s", p.Protocol)
	}
}

func tunInboundForOS() map[string]any {
	inb := map[string]any{
		"type":         "tun",
		"tag":          "tun-in",
		"address":      []string{"172.19.0.1/30"},
		"auto_route":   true,
		"strict_route": true,
	}
	switch runtime.GOOS {
	case "windows":
		inb["interface_name"] = "SkrepaTunnel"
		inb["stack"] = "mixed"
	case "darwin":
		inb["stack"] = "system"
	default:
		inb["interface_name"] = "skrepa0"
		inb["stack"] = "system"
	}
	return inb
}

func writeJSONAtomic(path string, v any, perm os.FileMode) error {
	var buf strings.Builder
	enc := json.NewEncoder(&buf)
	enc.SetEscapeHTML(false)
	enc.SetIndent("", "  ")
	if err := enc.Encode(v); err != nil {
		return err
	}
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, []byte(buf.String()), perm); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}

func copyFile(src, dst string) error {
	in, err := os.Open(src)
	if err != nil {
		return err
	}
	defer in.Close()
	tmp := dst + ".tmp"
	out, err := os.OpenFile(tmp, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, 0o644)
	if err != nil {
		return err
	}
	if _, err := io.Copy(out, in); err != nil {
		out.Close()
		_ = os.Remove(tmp)
		return err
	}
	if err := out.Close(); err != nil {
		_ = os.Remove(tmp)
		return err
	}
	return os.Rename(tmp, dst)
}
