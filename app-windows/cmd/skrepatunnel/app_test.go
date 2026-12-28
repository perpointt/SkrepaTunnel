package main

import (
	"os"
	"path/filepath"
	"testing"
)

func TestNormalizeDomainAndIP(t *testing.T) {
	if got := NormalizeDomain("https://www.Example.COM:8443/path?a=1"); got != "example.com" {
		t.Fatalf("NormalizeDomain got %q, want example.com", got)
	}
	if got := SuggestedRootDomain("api.sub.example.co.uk"); got != "example.co.uk" {
		t.Fatalf("SuggestedRootDomain got %q, want example.co.uk", got)
	}
	if got := SuggestedRootDomain("cdn.sub.openai.com"); got != "openai.com" {
		t.Fatalf("SuggestedRootDomain got %q, want openai.com", got)
	}

	cases := []struct {
		in   string
		want string
		ok   bool
	}{
		{"38.7.145.241", "38.7.145.241/32", true},
		{"38.7.145.0/24", "38.7.145.0/24", true},
		{"http://38.7.145.241:8080/login", "38.7.145.241/32", true},
		{"root@1.2.3.4", "1.2.3.4/32", true},
		{"[2001:db8::1]:443", "2001:db8::1/128", true},
		{"2001:db8::/32", "2001:db8::/32", true},
		{"example.com", "", false},
	}
	for _, tc := range cases {
		got, ok := NormalizeIPOrCIDR(tc.in)
		if ok != tc.ok || got != tc.want {
			t.Fatalf("NormalizeIPOrCIDR(%q) = (%q, %v), want (%q, %v)", tc.in, got, ok, tc.want, tc.ok)
		}
	}
}

func TestURIParser(t *testing.T) {
	p1, err := ParseURI("hy2://secretpass@lt.example.com:443/?sni=lt.example.com&obfs=salamander&obfs-password=obfs123&mport=20000-40000#Lithuania%20HY2")
	if err != nil {
		t.Fatalf("hy2 parse error: %v", err)
	}
	if p1.Protocol != "hysteria2" || p1.Name != "Lithuania HY2" || p1.ServerPorts != "20000:40000" || p1.ObfsPassword != "obfs123" || p1.Password != "secretpass" {
		t.Fatalf("unexpected hy2 profile: %+v", p1)
	}

	p2, err := ParseURI("anytls://pw999@entry.example.com:443/?sni=entry.example.com&fp=firefox#Backup%20AnyTLS")
	if err != nil {
		t.Fatalf("anytls parse error: %v", err)
	}
	if p2.Protocol != "anytls" || p2.Password != "pw999" || p2.Fingerprint != "firefox" {
		t.Fatalf("unexpected anytls profile: %+v", p2)
	}

	p3, err := ParseURI("vless://11111111-2222-3333-4444-555555555555@cdn.example.com:443?type=httpupgrade&security=tls&path=%2Fws-test&host=cdn.example.com#CDN")
	if err != nil {
		t.Fatalf("vless httpupgrade parse error: %v", err)
	}
	if p3.Protocol != "vless_httpupgrade" || p3.Path != "/ws-test" || p3.UUID != "11111111-2222-3333-4444-555555555555" {
		t.Fatalf("unexpected vless httpupgrade profile: %+v", p3)
	}

	p4, err := ParseURI("vless://11111111-2222-3333-4444-555555555555@1.2.3.4:443?security=reality&sni=www.microsoft.com&pbk=PUBKEY&sid=abcd1234&fp=chrome#Exit%20Reality")
	if err != nil {
		t.Fatalf("vless reality parse error: %v", err)
	}
	if p4.Protocol != "vless_reality" || p4.RealityPublicKey != "PUBKEY" || p4.RealityShortID != "abcd1234" {
		t.Fatalf("unexpected vless reality profile: %+v", p4)
	}
}

func TestConfigBuilderAndSingBoxCheck(t *testing.T) {
	tmp := t.TempDir()
	paths := AppPaths{
		ExeDir:  tmp,
		DataDir: tmp,
	}
	if err := BootstrapDataDirectory(paths); err != nil {
		t.Fatalf("bootstrap failed: %v", err)
	}

	// Copy real .srs files from client-mac/rulesets if available so sing-box check verifies rule_sets too
	repoRulesets := filepath.Join("..", "..", "..", "client-mac", "rulesets")
	if entries, err := os.ReadDir(repoRulesets); err == nil {
		for _, e := range entries {
			if filepath.Ext(e.Name()) == ".srs" {
				_ = copyFile(filepath.Join(repoRulesets, e.Name()), filepath.Join(paths.RulesetsDir(), e.Name()))
			}
		}
	}

	// Add all 4 protocol types to verify complete schema compatibility with sing-box 1.14
	pf := ProfilesFile{
		DefaultProfileID: "hy2-main",
		Profiles: []ServerProfile{
			{
				ID: "hy2-main", Name: "HY2", Protocol: "hysteria2", Enabled: true,
				Server: "1.2.3.4", ServerPort: 443, ServerPorts: "20000:40000", HopInterval: "30s",
				SNI: "app.example.com", Password: "pass", ObfsPassword: "obfs", UpMbps: 100, DownMbps: 100,
			},
			{
				ID: "anytls-1", Name: "AnyTLS", Protocol: "anytls", Enabled: true,
				Server: "1.2.3.4", ServerPort: 443, SNI: "app.example.com", Password: "pass", Fingerprint: "chrome",
			},
			{
				ID: "vless-cdn", Name: "VLESS CDN", Protocol: "vless_httpupgrade", Enabled: true,
				Server: "cdn.example.com", ServerPort: 443, SNI: "cdn.example.com",
				UUID: "11111111-2222-3333-4444-555555555555", Path: "/ws", Fingerprint: "chrome",
			},
			{
				ID: "vless-real", Name: "VLESS REALITY", Protocol: "vless_reality", Enabled: true,
				Server: "5.6.7.8", ServerPort: 443, SNI: "www.microsoft.com",
				UUID: "11111111-2222-3333-4444-555555555555", RealityPublicKey: "jK2M9sT4vX1wQ8rP6nL0bH5cF3dG7yZ2aE4uI9oW1xM",
				RealityShortID: "a1b2c3d4", Fingerprint: "chrome",
			},
		},
	}
	if err := writeJSONAtomic(paths.ProfilesPath(), pf, 0o600); err != nil {
		t.Fatalf("write profiles: %v", err)
	}

	singboxBin := "/opt/homebrew/bin/sing-box"
	if _, err := os.Stat(singboxBin); err != nil {
		singboxBin = ""
	}

	pCount, rsCount, err := BuildConfigs(paths, "192.168.1.1", singboxBin)
	if err != nil {
		t.Fatalf("BuildConfigs failed: %v", err)
	}
	if pCount != 4 {
		t.Fatalf("expected 4 profiles, got %d", pCount)
	}
	t.Logf("Validated sing-box 1.14 configs successfully (%d profiles, %d rule_sets, singbox=%q)", pCount, rsCount, singboxBin)
}
