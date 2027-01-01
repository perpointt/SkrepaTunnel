package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"io/fs"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
)

type roundTripFunc func(*http.Request) (*http.Response, error)

func (f roundTripFunc) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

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

	// Distinct host vs sni on VLESS HTTPUpgrade must preserve both
	p5, err := ParseURI("vless://11111111-2222-3333-4444-555555555555@1.2.3.4:443?type=httpupgrade&security=tls&sni=edge.example.com&host=cdn.example.com&path=%2Fws#SplitHost")
	if err != nil {
		t.Fatalf("vless split host parse error: %v", err)
	}
	if p5.SNI != "edge.example.com" || p5.TransportHost != "cdn.example.com" {
		t.Fatalf("expected sni=edge.example.com transport_host=cdn.example.com, got %+v", p5)
	}

	// Unsupported plain VLESS TCP/TLS (non-REALITY, non-HTTPUpgrade/WS) must return explicit error
	if _, err := ParseURI("vless://11111111-2222-3333-4444-555555555555@1.2.3.4:443?security=tls&type=tcp#PlainTLS"); !errors.Is(err, ErrUnsupportedVlessMode) {
		t.Fatalf("expected ErrUnsupportedVlessMode, got %v", err)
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

	// Verify generated client-config.json routes process_name DNS via dns-vpn and scopes UDP/443 reject (not global)
	rawCfg, err := os.ReadFile(paths.ClientCfgPath())
	if err != nil {
		t.Fatalf("read client-config.json: %v", err)
	}
	var parsedCfg map[string]any
	if err := json.Unmarshal(rawCfg, &parsedCfg); err != nil {
		t.Fatalf("unmarshal client-config.json: %v", err)
	}
	dnsObj := parsedCfg["dns"].(map[string]any)
	foundProcDNS := false
	for _, r := range dnsObj["rules"].([]any) {
		rm := r.(map[string]any)
		if _, ok := rm["process_name"]; ok && rm["server"] == "dns-vpn" {
			foundProcDNS = true
		}
	}
	if !foundProcDNS {
		t.Fatalf("dns.rules missing process_name -> dns-vpn rule (DNS leak for VPN apps)")
	}
	routeObj := parsedCfg["route"].(map[string]any)
	for _, r := range routeObj["rules"].([]any) {
		rm := r.(map[string]any)
		if rm["network"] == "udp" && rm["action"] == "reject" && len(rm) == 3 {
			t.Fatalf("found global unscoped udp/443 reject rule: %v", rm)
		}
	}

	// Verify BuildTestConfigOnly does not overwrite client-config.json
	origClientCfg := string(rawCfg)
	if _, err := BuildTestConfigOnly(paths, singboxBin); err != nil {
		t.Fatalf("BuildTestConfigOnly failed: %v", err)
	}
	afterClientCfg, _ := os.ReadFile(paths.ClientCfgPath())
	if string(afterClientCfg) != origClientCfg {
		t.Fatalf("BuildTestConfigOnly unexpectedly modified client-config.json")
	}

	t.Logf("Validated sing-box 1.14 configs successfully (%d profiles, %d rule_sets, singbox=%q)", pCount, rsCount, singboxBin)
}

func TestHTTPHandlerTokenAndPickExe(t *testing.T) {
	tmp := t.TempDir()
	state := NewAppState(AppPaths{ExeDir: tmp, DataDir: tmp})
	uiSubFS, err := fs.Sub(embeddedUI, "ui")
	if err != nil {
		t.Fatalf("fs.Sub ui: %v", err)
	}

	const testToken = "deadbeef0123456789abcdef"
	var pickPath string
	var pickErr error
	handler := state.HTTPHandler(testToken, uiSubFS, nil, func() (string, error) {
		return pickPath, pickErr
	})

	// 1. index.html must keep window.__SKREPA_TOKEN__ and inject the token into its string value.
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/", nil))
	if rec.Code != http.StatusOK {
		t.Fatalf("GET / status = %d, want 200", rec.Code)
	}
	body := rec.Body.String()
	wantSnippet := `window.__SKREPA_TOKEN__ = "` + testToken + `";`
	if !strings.Contains(body, wantSnippet) {
		t.Fatalf("GET / missing token assignment %q", wantSnippet)
	}
	if strings.Contains(body, uiTokenPlaceholder) {
		t.Fatalf("GET / still contains unreplaced placeholder %q", uiTokenPlaceholder)
	}

	// 2. /api/state requires matching X-Skrepa-Token.
	rec = httptest.NewRecorder()
	handler.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/state", nil))
	if rec.Code != http.StatusForbidden {
		t.Fatalf("GET /api/state without token = %d, want 403", rec.Code)
	}

	req := httptest.NewRequest(http.MethodGet, "/api/state", nil)
	req.Header.Set("X-Skrepa-Token", testToken)
	rec = httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("GET /api/state with token = %d, want 200", rec.Code)
	}

	// 3. /api/rules/pick-exe validates platform-specific executable paths & cancel.
	if runtime.GOOS == "windows" {
		pickCases := []struct {
			name     string
			path     string
			wantCode int
			wantName string
		}{
			{"cancel", "", http.StatusOK, ""},
			{"valid_windows_path", `C:\Program Files\Telegram Desktop\Telegram.exe`, http.StatusOK, "Telegram.exe"},
			{"valid_upper_ext", `D:\Apps\CURSOR.EXE`, http.StatusOK, "CURSOR.EXE"},
			{"reject_txt", `C:\Users\me\notes.txt`, http.StatusBadRequest, ""},
			{"reject_bare_ext", `C:\Users\me\.exe`, http.StatusBadRequest, ""},
		}
		for _, tc := range pickCases {
			t.Run(tc.name, func(t *testing.T) {
				pickPath = tc.path
				pickErr = nil
				req := httptest.NewRequest(http.MethodPost, "/api/rules/pick-exe", nil)
				req.Header.Set("X-Skrepa-Token", testToken)
				rec := httptest.NewRecorder()
				handler.ServeHTTP(rec, req)
				if rec.Code != tc.wantCode {
					t.Fatalf("status = %d, want %d (body=%s)", rec.Code, tc.wantCode, rec.Body.String())
				}
				var resp map[string]any
				if err := json.Unmarshal(rec.Body.Bytes(), &resp); err != nil {
					t.Fatalf("invalid JSON response: %v", err)
				}
				if tc.wantCode == http.StatusOK {
					if got, _ := resp["name"].(string); got != tc.wantName {
						t.Fatalf("name = %q, want %q", got, tc.wantName)
					}
				} else if msg, _ := resp["error"].(string); msg == "" {
					t.Fatalf("expected non-empty error message")
				}
			})
		}
	} else {
		// Verify Windows-specific validation explicitly via extractExeFilenameForOS
		if got, err := extractExeFilenameForOS(`C:\Program Files\Telegram Desktop\Telegram.exe`, "windows"); err != nil || got != "Telegram.exe" {
			t.Fatalf("windows extract = (%q, %v), want Telegram.exe", got, err)
		}
		if _, err := extractExeFilenameForOS(`C:\Users\me\notes.txt`, "windows"); err == nil {
			t.Fatalf("expected error for .txt on windows")
		}
		if _, err := extractExeFilenameForOS(`C:\Users\me\.exe`, "windows"); err == nil {
			t.Fatalf("expected error for bare .exe on windows")
		}
		// Verify Unix paths via HTTP handler
		pickCases := []struct {
			name     string
			path     string
			wantCode int
			wantName string
		}{
			{"cancel", "", http.StatusOK, ""},
			{"valid_macos_app", "/Applications/Telegram.app", http.StatusOK, "Telegram"},
			{"valid_linux_bin", "/usr/bin/telegram-desktop", http.StatusOK, "telegram-desktop"},
			{"reject_dotfile", "/tmp/.exe", http.StatusBadRequest, ""},
		}
		for _, tc := range pickCases {
			t.Run(tc.name, func(t *testing.T) {
				pickPath = tc.path
				pickErr = nil
				req := httptest.NewRequest(http.MethodPost, "/api/rules/pick-exe", nil)
				req.Header.Set("X-Skrepa-Token", testToken)
				rec := httptest.NewRecorder()
				handler.ServeHTTP(rec, req)
				if rec.Code != tc.wantCode {
					t.Fatalf("status = %d, want %d (body=%s)", rec.Code, tc.wantCode, rec.Body.String())
				}
				var resp map[string]any
				if err := json.Unmarshal(rec.Body.Bytes(), &resp); err != nil {
					t.Fatalf("invalid JSON response: %v", err)
				}
				if tc.wantCode == http.StatusOK {
					if got, _ := resp["name"].(string); got != tc.wantName {
						t.Fatalf("name = %q, want %q", got, tc.wantName)
					}
				}
			})
		}
	}
}

func TestUpdaterSemverAndGitHubCheck(t *testing.T) {
	if compareSemver("1.1.0", "1.0.0") != 1 {
		t.Fatalf("expected 1.1.0 > 1.0.0")
	}
	if compareSemver("v1.0.10", "v1.0.9") != 1 {
		t.Fatalf("expected 1.0.10 > 1.0.9")
	}
	if compareSemver("1.0.0", "v1.0.0") != 0 {
		t.Fatalf("expected 1.0.0 == v1.0.0")
	}
	if compareSemver("0.9.9", "1.0.0") != -1 {
		t.Fatalf("expected 0.9.9 < 1.0.0")
	}

	checksums := "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa  SkrepaTunnel-v1.2.0-windows-amd64-setup.exe\n" +
		"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb  SkrepaTunnel-v1.2.0-macos-arm64.zip\n" +
		"cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc *SkrepaTunnel-v1.2.0-linux-amd64.deb\n"
	if got := parseChecksumForFile(checksums, "SkrepaTunnel-v1.2.0-linux-amd64.deb"); got != strings.Repeat("c", 64) {
		t.Fatalf("parseChecksumForFile got %q", got)
	}

	assets := []ghAsset{
		{Name: "SkrepaTunnel-v1.2.0-windows-amd64-setup.exe", BrowserDownloadURL: "https://example.com/win.exe"},
		{Name: "SkrepaTunnel-v1.2.0-macos-arm64.zip", BrowserDownloadURL: "https://example.com/mac-arm64.zip"},
		{Name: "SkrepaTunnel-v1.2.0-macos-arm64.dmg", BrowserDownloadURL: "https://example.com/mac-arm64.dmg"},
		{Name: "SkrepaTunnel-v1.2.0-linux-amd64.deb", BrowserDownloadURL: "https://example.com/linux.deb"},
		{Name: "SHA256SUMS.txt", BrowserDownloadURL: "https://example.com/SHA256SUMS.txt"},
	}
	if n, u, cs := pickReleaseAsset(assets, "windows", "amd64"); n != "SkrepaTunnel-v1.2.0-windows-amd64-setup.exe" || u != "https://example.com/win.exe" || cs == "" {
		t.Fatalf("windows asset pick mismatch: %q %q %q", n, u, cs)
	}
	if n, _, _ := pickReleaseAsset(assets, "darwin", "arm64"); n != "SkrepaTunnel-v1.2.0-macos-arm64.zip" {
		t.Fatalf("darwin arm64 asset pick mismatch: %q", n)
	}
	if n, _, _ := pickReleaseAsset(assets, "linux", "amd64"); n != "SkrepaTunnel-v1.2.0-linux-amd64.deb" {
		t.Fatalf("linux amd64 asset pick mismatch: %q", n)
	}

	payload, _ := json.Marshal(ghRelease{
		TagName: "v2.0.0",
		HTMLURL: "https://github.com/perpointt/SkrepaTunnel/releases/tag/v2.0.0",
		Body:    "New features",
		Assets:  assets,
	})

	origClient := updaterHTTPClient
	updaterHTTPClient = &http.Client{
		Transport: roundTripFunc(func(r *http.Request) (*http.Response, error) {
			return &http.Response{
				StatusCode: http.StatusOK,
				Body:       io.NopCloser(bytes.NewReader(payload)),
				Header:     make(http.Header),
			}, nil
		}),
	}
	defer func() { updaterHTTPClient = origClient }()

	info, err := CheckForUpdates("1.0.0")
	if err != nil {
		t.Fatalf("CheckForUpdates failed: %v", err)
	}
	if !info.HasUpdate || info.LatestVersion != "2.0.0" {
		t.Fatalf("unexpected UpdateInfo: %+v", info)
	}
}

func TestKillSwitchRulesAndErrorFormatting(t *testing.T) {
	rules := buildKillSwitchRules(`C:\SkrepaTunnel\bin\sing-box.exe`)
	names := killSwitchRuleNames()
	if len(rules) != len(names) || len(rules) == 0 {
		t.Fatalf("rule/name count mismatch: %d vs %d", len(rules), len(names))
	}

	seen := map[string]bool{}
	for i, r := range rules {
		if r.Name == "" || seen[r.Name] {
			t.Fatalf("invalid or duplicate rule name %q", r.Name)
		}
		seen[r.Name] = true
		if names[i] != r.Name {
			t.Fatalf("killSwitchRuleNames()[%d] = %q, want %q", i, names[i], r.Name)
		}
		joined := strings.Join(r.netshAddArgs(), " ")
		if !strings.Contains(joined, "name="+r.Name) {
			t.Fatalf("netsh args missing name=%s: %s", r.Name, joined)
		}
		if strings.Contains(joined, "255.255.255.255/32") {
			t.Fatalf("rule %s must not contain 255.255.255.255/32", r.Name)
		}
		if strings.Contains(joined, "::1") {
			t.Fatalf("rule %s must not contain ::1 (rejected by Windows Firewall)", r.Name)
		}
	}

	if got := firstErrorLine("\r\n  Недопустимый параметр.\r\n\r\nИспользование: add rule ...", errors.New("exit 1")); got != "Недопустимый параметр." {
		t.Fatalf("firstErrorLine got %q", got)
	}
	if got := firstErrorLine("   \r\n  ", errors.New("exit status 1")); got != "exit status 1" {
		t.Fatalf("firstErrorLine fallback got %q", got)
	}
}

func TestNormalizeProcessNames(t *testing.T) {
	got, changed := normalizeProcessNames([]string{
		`  "C:\Program Files\Telegram\Telegram.exe" `,
		"telegram.exe",
		"Cursor.exe",
		"",
		"   ",
		"/usr/bin/Discord.exe",
	})
	if !changed {
		t.Fatalf("expected changed=true")
	}
	want := []string{"Telegram.exe", "Cursor.exe", "Discord.exe"}
	if len(got) != len(want) {
		t.Fatalf("got %v, want %v", got, want)
	}
	for i := range want {
		if got[i] != want[i] {
			t.Fatalf("got[%d] = %q, want %q", i, got[i], want[i])
		}
	}
}

func TestHTTPHandlerHardeningAndSRSValidation(t *testing.T) {
	tmp := t.TempDir()
	state := NewAppState(AppPaths{ExeDir: tmp, DataDir: tmp})
	uiSubFS, err := fs.Sub(embeddedUI, "ui")
	if err != nil {
		t.Fatalf("fs.Sub ui: %v", err)
	}
	const tok = "testtoken123"
	handler := state.HTTPHandler(tok, uiSubFS, nil, nil)

	// Non-loopback Host header (DNS rebinding) must be rejected with 403
	reqBadHost := httptest.NewRequest(http.MethodGet, "/", nil)
	reqBadHost.Host = "evil.attacker.com:12345"
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, reqBadHost)
	if rec.Code != http.StatusForbidden {
		t.Fatalf("non-loopback Host status = %d, want 403", rec.Code)
	}

	// Non-loopback Origin header on API must be rejected with 403
	reqBadOrigin := httptest.NewRequest(http.MethodGet, "/api/state", nil)
	reqBadOrigin.Header.Set("X-Skrepa-Token", tok)
	reqBadOrigin.Header.Set("Origin", "https://evil.example")
	rec = httptest.NewRecorder()
	handler.ServeHTTP(rec, reqBadOrigin)
	if rec.Code != http.StatusForbidden {
		t.Fatalf("non-loopback Origin status = %d, want 403", rec.Code)
	}

	// GET to POST-only endpoint must return 405 Method Not Allowed (not 200 empty)
	reqWrongMethod := httptest.NewRequest(http.MethodGet, "/api/vpn/toggle", nil)
	reqWrongMethod.Header.Set("X-Skrepa-Token", tok)
	rec = httptest.NewRecorder()
	handler.ServeHTTP(rec, reqWrongMethod)
	if rec.Code != http.StatusMethodNotAllowed {
		t.Fatalf("GET /api/vpn/toggle status = %d, want 405", rec.Code)
	}

	// downloadRuleSet must reject non-SRS HTML block pages without overwriting an existing .srs file
	mockClient := &http.Client{
		Transport: roundTripFunc(func(r *http.Request) (*http.Response, error) {
			body := "SRS\x02payload-bytes"
			if r.URL.Path == "/bad" {
				body = "<html>ISP Block Page</html>"
			}
			return &http.Response{
				StatusCode: http.StatusOK,
				Body:       io.NopCloser(bytes.NewBufferString(body)),
				Header:     make(http.Header),
			}, nil
		}),
	}

	dst := filepath.Join(tmp, "test.srs")
	origContent := "SRS\x02original"
	if err := os.WriteFile(dst, []byte(origContent), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := downloadRuleSet(mockClient, "https://rules.test/bad", dst); err == nil {
		t.Fatalf("expected error for invalid SRS magic header")
	}
	gotBytes, _ := os.ReadFile(dst)
	if string(gotBytes) != origContent {
		t.Fatalf("existing .srs file was corrupted after failed download: %q", string(gotBytes))
	}
	if err := downloadRuleSet(mockClient, "https://rules.test/good", dst); err != nil {
		t.Fatalf("expected valid SRS download to succeed: %v", err)
	}
	gotBytes, _ = os.ReadFile(dst)
	if string(gotBytes) != "SRS\x02payload-bytes" {
		t.Fatalf("unexpected downloaded .srs content: %q", string(gotBytes))
	}
}

func TestDualRoutingModesAndAPI(t *testing.T) {
	tmp := t.TempDir()
	paths := AppPaths{ExeDir: tmp, DataDir: tmp}
	if err := BootstrapDataDirectory(paths); err != nil {
		t.Fatalf("bootstrap failed: %v", err)
	}

	pf := ProfilesFile{
		DefaultProfileID: "hy2-main",
		Profiles: []ServerProfile{
			{
				ID: "hy2-main", Name: "HY2", Protocol: "hysteria2", Enabled: true,
				Server: "1.2.3.4", ServerPort: 443, SNI: "app.example.com", Password: "pass",
			},
		},
	}
	if err := writeJSONAtomic(paths.ProfilesPath(), pf, 0o600); err != nil {
		t.Fatalf("write profiles: %v", err)
	}

	// Switch to global mode ("Исключения без VPN") with independent bypass exceptions
	rules := DefaultRulesForOS()
	rules.RoutingMode = RoutingModeGlobal
	rules.GlobalBypass.BypassDomainSuffixes = []string{"example.org", "10.20.30.40"}
	rules.GlobalBypass.BypassProcessNames = []string{"LocalTool"}
	MigrateStrayIPs(&rules)
	if !containsString(rules.GlobalBypass.BypassIpCidrs, "10.20.30.40/32") {
		t.Fatalf("expected stray IP migrated into global_bypass.bypass_ip_cidrs: %+v", rules.GlobalBypass)
	}
	if err := writeJSONAtomic(paths.RulesPath(), rules, 0o644); err != nil {
		t.Fatalf("write rules: %v", err)
	}

	singboxBin := "/opt/homebrew/bin/sing-box"
	if _, err := os.Stat(singboxBin); err != nil {
		singboxBin = ""
	}
	if _, _, err := BuildConfigs(paths, "192.168.1.1", singboxBin); err != nil {
		t.Fatalf("BuildConfigs in global mode failed: %v", err)
	}

	rawCfg, err := os.ReadFile(paths.ClientCfgPath())
	if err != nil {
		t.Fatalf("read client-config.json: %v", err)
	}
	var parsed map[string]any
	if err := json.Unmarshal(rawCfg, &parsed); err != nil {
		t.Fatalf("unmarshal client-config.json: %v", err)
	}
	routeObj := parsed["route"].(map[string]any)
	dnsObj := parsed["dns"].(map[string]any)
	if routeObj["final"] != "proxy-select" {
		t.Fatalf("global mode route.final = %v, want proxy-select", routeObj["final"])
	}
	if dnsObj["final"] != "dns-vpn" {
		t.Fatalf("global mode dns.final = %v, want dns-vpn", dnsObj["final"])
	}

	// Verify HTTP API: /api/mode/select, /api/preferences/save, /api/onboarding/complete
	state := NewAppState(paths)
	uiSubFS, err := fs.Sub(embeddedUI, "ui")
	if err != nil {
		t.Fatalf("fs.Sub ui: %v", err)
	}
	const tok = "dualmodetoken"
	handler := state.HTTPHandler(tok, uiSubFS, nil, nil)

	postJSON := func(path, body string) *httptest.ResponseRecorder {
		req := httptest.NewRequest(http.MethodPost, path, strings.NewReader(body))
		req.Header.Set("X-Skrepa-Token", tok)
		req.Header.Set("Content-Type", "application/json")
		rec := httptest.NewRecorder()
		handler.ServeHTTP(rec, req)
		return rec
	}

	if rec := postJSON("/api/mode/select", `{"mode":"selective"}`); rec.Code != http.StatusOK {
		t.Fatalf("/api/mode/select selective status = %d, body = %s", rec.Code, rec.Body.String())
	}
	if state.Snapshot().Rules.EffectiveMode() != RoutingModeSelective {
		t.Fatalf("expected selective mode after switch")
	}

	if rec := postJSON("/api/preferences/save", `{"auto_connect":true}`); rec.Code != http.StatusOK {
		t.Fatalf("/api/preferences/save status = %d, body = %s", rec.Code, rec.Body.String())
	}
	if !state.Snapshot().Preferences.AutoConnect {
		t.Fatalf("expected auto_connect=true")
	}

	if rec := postJSON("/api/onboarding/complete", `{}`); rec.Code != http.StatusOK {
		t.Fatalf("/api/onboarding/complete status = %d, body = %s", rec.Code, rec.Body.String())
	}
	if !state.Snapshot().Rules.OnboardingCompleted {
		t.Fatalf("expected onboarding_completed=true")
	}
}
