package main

import "time"

// CtlStatus represents the live VPN and network state, matching macOS CtlStatus JSON.
type CtlStatus struct {
	VpnRunning        bool   `json:"vpn_running"`
	PID               int    `json:"pid"`
	KillSwitchEnabled bool   `json:"killswitch_enabled"`
	FirewallLoaded    bool   `json:"firewall_loaded"`
	ClashApiUp        bool   `json:"clash_api_up"`
	ActiveInterface   string `json:"active_interface"`
	NetworkService    string `json:"network_service"`
	DirectDNS         string `json:"direct_dns"`
	IsAdmin           bool   `json:"is_admin"`
	SingboxFound      bool   `json:"singbox_found"`
	WintunFound       bool   `json:"wintun_found"`
}

const (
	RoutingModeSelective = "selective" // «Исключения через VPN»: всё напрямую, исключения → VPN
	RoutingModeGlobal    = "global"    // «Исключения без VPN»: всё через VPN, исключения → напрямую
)

// GlobalBypassConfig holds the independent exception set for the "global" routing mode.
type GlobalBypassConfig struct {
	BypassDomains        []string `json:"bypass_domains"`
	BypassDomainSuffixes []string `json:"bypass_domain_suffixes"`
	BypassDomainKeywords []string `json:"bypass_domain_keywords"`
	BypassIpCidrs        []string `json:"bypass_ip_cidrs"`
	BypassProcessNames   []string `json:"bypass_process_names"`
	BypassRuleSets       []string `json:"bypass_rule_sets"`
}

func (g *GlobalBypassConfig) EnsureNonNil() {
	if g.BypassDomains == nil {
		g.BypassDomains = []string{}
	}
	if g.BypassDomainSuffixes == nil {
		g.BypassDomainSuffixes = []string{}
	}
	if g.BypassDomainKeywords == nil {
		g.BypassDomainKeywords = []string{}
	}
	if g.BypassIpCidrs == nil {
		g.BypassIpCidrs = []string{}
	}
	if g.BypassProcessNames == nil {
		g.BypassProcessNames = []string{}
	}
	if g.BypassRuleSets == nil {
		g.BypassRuleSets = []string{}
	}
}

// VpnRulesConfig mirrors vpn-rules.json used by SkrepaTunnel.
type VpnRulesConfig struct {
	Comment              string             `json:"_comment,omitempty"`
	RoutingMode          string             `json:"routing_mode,omitempty"`
	OnboardingCompleted  bool               `json:"onboarding_completed,omitempty"`
	VpnDomains           []string           `json:"vpn_domains"`
	VpnDomainSuffixes    []string           `json:"vpn_domain_suffixes"`
	VpnDomainKeywords    []string           `json:"vpn_domain_keywords"`
	VpnIpCidrs           []string           `json:"vpn_ip_cidrs"`
	VpnProcessNames      []string           `json:"vpn_process_names"`
	DirectDomainSuffixes []string           `json:"direct_domain_suffixes"`
	DirectIpCidrs        []string           `json:"direct_ip_cidrs"`
	EnabledRuleSets      []string           `json:"enabled_rule_sets"`
	GlobalBypass         GlobalBypassConfig `json:"global_bypass"`
}

func (r VpnRulesConfig) EffectiveMode() string {
	if r.RoutingMode == RoutingModeGlobal {
		return RoutingModeGlobal
	}
	return RoutingModeSelective
}

func (r *VpnRulesConfig) EnsureNonNil() {
	if r.RoutingMode != RoutingModeGlobal {
		r.RoutingMode = RoutingModeSelective
	}
	if r.VpnDomains == nil {
		r.VpnDomains = []string{}
	}
	if r.VpnDomainSuffixes == nil {
		r.VpnDomainSuffixes = []string{}
	}
	if r.VpnDomainKeywords == nil {
		r.VpnDomainKeywords = []string{}
	}
	if r.VpnIpCidrs == nil {
		r.VpnIpCidrs = []string{}
	}
	if r.VpnProcessNames == nil {
		r.VpnProcessNames = []string{}
	}
	if r.DirectDomainSuffixes == nil {
		r.DirectDomainSuffixes = []string{}
	}
	if r.DirectIpCidrs == nil {
		r.DirectIpCidrs = []string{}
	}
	if r.EnabledRuleSets == nil {
		r.EnabledRuleSets = []string{}
	}
	r.GlobalBypass.EnsureNonNil()
}

// AppPreferences stores lightweight desktop app preferences.
type AppPreferences struct {
	AutoConnect bool `json:"auto_connect"`
}

// RuleSetMeta describes one of the 21 bundled .srs rule-set databases.
type RuleSetMeta struct {
	ID          string `json:"id"`
	Title       string `json:"title"`
	Category    string `json:"category"`
	Description string `json:"description"`
	URL         string `json:"-"`
	IsDomain    bool   `json:"is_domain"`
}

const (
	metaCubeXBase = "https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/sing/geo"
	refilterBase  = "https://github.com/1andrevich/Re-filter-lists/releases/latest/download"
)

var RuleSetCategories = []string{
	"ИИ-сервисы",
	"Разработка",
	"Соцсети и медиа",
	"Продуктивность",
	"База блокировок РФ",
}

var RuleSetCatalog = []RuleSetMeta{
	// ИИ-сервисы
	{ID: "geosite-openai", Title: "OpenAI / ChatGPT", Category: "ИИ-сервисы", Description: "Все домены ChatGPT, OpenAI API, oaistatic и CDN.", URL: metaCubeXBase + "/geosite/openai.srs", IsDomain: true},
	{ID: "geosite-anthropic", Title: "Anthropic / Claude", Category: "ИИ-сервисы", Description: "Claude.ai, Anthropic API и служебные домены.", URL: metaCubeXBase + "/geosite/anthropic.srs", IsDomain: true},
	{ID: "geosite-category-ai", Title: "Прочие ИИ-сервисы", Category: "ИИ-сервисы", Description: "Gemini, Perplexity, Midjourney, HuggingFace, Cursor и др.", URL: metaCubeXBase + "/geosite/category-ai-!cn.srs", IsDomain: true},

	// Разработка
	{ID: "geosite-github", Title: "GitHub", Category: "Разработка", Description: "github.com, raw.githubusercontent.com, gist, ghcr и CDN.", URL: metaCubeXBase + "/geosite/github.srs", IsDomain: true},
	{ID: "geosite-docker", Title: "Docker Hub", Category: "Разработка", Description: "Реестр образов Docker (hub.docker.com, registry-1.docker.io).", URL: metaCubeXBase + "/geosite/docker.srs", IsDomain: true},
	{ID: "geosite-jetbrains", Title: "JetBrains", Category: "Разработка", Description: "Лицензии, плагины и обновления IDE JetBrains.", URL: metaCubeXBase + "/geosite/jetbrains.srs", IsDomain: true},
	{ID: "geosite-google", Title: "Google (поиск, API, Gemini)", Category: "Разработка", Description: "Google сервисы, Gemini, AI Studio, Google Cloud и API.", URL: metaCubeXBase + "/geosite/google.srs", IsDomain: true},

	// Соцсети и медиа
	{ID: "geosite-youtube", Title: "YouTube", Category: "Соцсети и медиа", Description: "youtube.com, googlevideo.com, ytimg.com — стабильное видео без замедления.", URL: metaCubeXBase + "/geosite/youtube.srs", IsDomain: true},
	{ID: "geosite-telegram", Title: "Telegram (домены)", Category: "Соцсети и медиа", Description: "t.me, telegram.org и веб-клиенты Telegram.", URL: metaCubeXBase + "/geosite/telegram.srs", IsDomain: true},
	{ID: "geoip-telegram", Title: "Telegram (IP-подсети)", Category: "Соцсети и медиа", Description: "Прямые IP-диапазоны дата-центров Telegram (нужно для нативного приложения).", URL: metaCubeXBase + "/geoip/telegram.srs", IsDomain: false},
	{ID: "geosite-instagram", Title: "Instagram", Category: "Соцсети и медиа", Description: "Домены и медиа-CDN Instagram.", URL: metaCubeXBase + "/geosite/instagram.srs", IsDomain: true},
	{ID: "geosite-facebook", Title: "Facebook / Meta", Category: "Соцсети и медиа", Description: "Facebook, Meta и связанные CDN.", URL: metaCubeXBase + "/geosite/facebook.srs", IsDomain: true},
	{ID: "geosite-twitter", Title: "X / Twitter", Category: "Соцсети и медиа", Description: "x.com, twitter.com, twimg.com.", URL: metaCubeXBase + "/geosite/twitter.srs", IsDomain: true},
	{ID: "geosite-discord", Title: "Discord", Category: "Соцсети и медиа", Description: "Домены, голос и медиа-серверы Discord.", URL: metaCubeXBase + "/geosite/discord.srs", IsDomain: true},
	{ID: "geosite-reddit", Title: "Reddit", Category: "Соцсети и медиа", Description: "reddit.com, redd.it, redditstatic, redditmedia.", URL: metaCubeXBase + "/geosite/reddit.srs", IsDomain: true},
	{ID: "geosite-spotify", Title: "Spotify", Category: "Соцсети и медиа", Description: "Музыка и авторизация Spotify.", URL: metaCubeXBase + "/geosite/spotify.srs", IsDomain: true},
	{ID: "geosite-netflix", Title: "Netflix", Category: "Соцсети и медиа", Description: "Netflix и fast.com.", URL: metaCubeXBase + "/geosite/netflix.srs", IsDomain: true},

	// Продуктивность
	{ID: "geosite-notion", Title: "Notion", Category: "Продуктивность", Description: "Notion и его CDN-файлы.", URL: metaCubeXBase + "/geosite/notion.srs", IsDomain: true},
	{ID: "geosite-figma", Title: "Figma", Category: "Продуктивность", Description: "Figma, плагины и синхронизация макетов.", URL: metaCubeXBase + "/geosite/figma.srs", IsDomain: true},

	// База блокировок РФ
	{ID: "refilter-domains", Title: "Re:filter — заблокированные домены РФ", Category: "База блокировок РФ", Description: "Сообщество Re:filter: тысячи доменов, заблокированных РКН и ТСПУ.", URL: refilterBase + "/ruleset-domain-refilter_domains.srs", IsDomain: true},
	{ID: "refilter-ips", Title: "Re:filter — заблокированные IP РФ", Category: "База блокировок РФ", Description: "IP-подсети сервисов, заблокированных в РФ по IP.", URL: refilterBase + "/ruleset-ip-refilter_ipsum.srs", IsDomain: false},
}

// ServerProfile mirrors secrets/profiles.json items.
type ServerProfile struct {
	ID               string `json:"id"`
	Name             string `json:"name"`
	Protocol         string `json:"protocol"`
	Enabled          bool   `json:"enabled"`
	Server           string `json:"server"`
	ServerPort       int    `json:"server_port"`
	ServerPorts      string `json:"server_ports"`
	HopInterval      string `json:"hop_interval"`
	SNI              string `json:"sni"`
	TransportHost    string `json:"transport_host,omitempty"`
	Password         string `json:"password"`
	ObfsPassword     string `json:"obfs_password"`
	UUID             string `json:"uuid"`
	Path             string `json:"path"`
	UpMbps           int    `json:"up_mbps"`
	DownMbps         int    `json:"down_mbps"`
	Fingerprint      string `json:"fingerprint"`
	RealityPublicKey string `json:"reality_public_key"`
	RealityShortID   string `json:"reality_short_id"`
	Notes            string `json:"notes"`
}

type ProfilesFile struct {
	DefaultProfileID string          `json:"default_profile_id"`
	Profiles         []ServerProfile `json:"profiles"`
}

func (pf *ProfilesFile) EnsureNonNil() {
	if pf.Profiles == nil {
		pf.Profiles = []ServerProfile{}
	}
}

// Clash API types
type ClashProxyGroup struct {
	Name string   `json:"name"`
	Now  string   `json:"now"`
	All  []string `json:"all"`
}

type ClashConnectionsResponse struct {
	DownloadTotal int64             `json:"downloadTotal"`
	UploadTotal   int64             `json:"uploadTotal"`
	Connections   []ClashConnection `json:"connections"`
}

type ClashConnection struct {
	ID          string        `json:"id"`
	Metadata    ClashMetadata `json:"metadata"`
	Upload      int64         `json:"upload"`
	Download    int64         `json:"download"`
	Start       string        `json:"start"`
	Chains      []string      `json:"chains"`
	Rule        string        `json:"rule"`
	RulePayload string        `json:"rulePayload"`
}

type ClashMetadata struct {
	Network         string `json:"network"`
	Type            string `json:"type"`
	SourceIP        string `json:"sourceIP"`
	DestinationIP   string `json:"destinationIP"`
	SourcePort      string `json:"sourcePort"`
	DestinationPort string `json:"destinationPort"`
	Host            string `json:"host"`
	ProcessPath     string `json:"processPath"`
}

// IpCheckResult holds external IP lookup info.
type IpCheckResult struct {
	IP        string    `json:"ip"`
	Country   string    `json:"country"`
	City      string    `json:"city"`
	ISP       string    `json:"isp"`
	ASN       string    `json:"asn"`
	IsHosting bool      `json:"is_hosting"`
	IsProxy   bool      `json:"is_proxy"`
	CheckedAt time.Time `json:"checked_at"`
}

// UpdateInfo describes the latest release status from GitHub Releases.
type UpdateInfo struct {
	CurrentVersion string    `json:"current_version"`
	LatestVersion  string    `json:"latest_version"`
	HasUpdate      bool      `json:"has_update"`
	ReleaseURL     string    `json:"release_url"`
	ReleaseNotes   string    `json:"release_notes"`
	AssetName      string    `json:"asset_name"`
	AssetURL       string    `json:"asset_url"`
	ChecksumsURL   string    `json:"checksums_url"`
	CheckedAt      time.Time `json:"checked_at,omitempty"`
	Error          string    `json:"error,omitempty"`
}

// AppSnapshot is returned by GET /api/state to the UI.
type AppSnapshot struct {
	Version             string          `json:"version"`
	Platform            string          `json:"platform"`
	PlatformName        string          `json:"platform_name"`
	FirewallName        string          `json:"firewall_name"`
	CanPickApp          bool            `json:"can_pick_app"`
	DataDir             string          `json:"data_dir"`
	Status              CtlStatus       `json:"status"`
	ActiveOutboundTag   string          `json:"active_outbound_tag"`
	AvailableOutbounds  []string        `json:"available_outbounds"`
	VpnStartedAt        int64           `json:"vpn_started_at"`
	DownloadTotal       int64           `json:"download_total"`
	UploadTotal         int64           `json:"upload_total"`
	DownloadBps         int64           `json:"download_bps"`
	UploadBps           int64           `json:"upload_bps"`
	ProxyDelays         map[string]int  `json:"proxy_delays"`
	Rules               VpnRulesConfig  `json:"rules"`
	Preferences         AppPreferences  `json:"preferences"`
	ProfilesFile        ProfilesFile    `json:"profiles_file"`
	RuleSetCatalog      []RuleSetMeta   `json:"rule_set_catalog"`
	RuleSetCategories   []string        `json:"rule_set_categories"`
	IPResult            *IpCheckResult  `json:"ip_result"`
	CheckingIP          bool            `json:"checking_ip"`
	RunningTransport    bool            `json:"running_transport_test"`
	TransportTestOutput string          `json:"transport_test_output"`
	UpdatingRuleSets    bool            `json:"updating_rule_sets"`
	UpdateInfo          *UpdateInfo     `json:"update_info,omitempty"`
	CheckingUpdate      bool            `json:"checking_update"`
	InstallingUpdate    bool            `json:"installing_update"`
	IsBusy              bool            `json:"is_busy"`
	BusyMessage         string          `json:"busy_message"`
}
