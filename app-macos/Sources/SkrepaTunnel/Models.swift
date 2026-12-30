import Foundation

// MARK: - Paths

enum AppPaths {
    static let requiredHelperVersion = 3

    static let dataDir: String = {
        if let env = ProcessInfo.processInfo.environment["SKREPA_DATA_DIR"], !env.isEmpty {
            return env
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/SkrepaTunnel").path
    }()

    static let rulesPath = "\(dataDir)/vpn-rules.json"
    static let profilesPath = "\(dataDir)/secrets/profiles.json"
    static let secretsPath = "\(dataDir)/secrets/server-secrets.json"
    static let rulesetsDir = "\(dataDir)/rulesets"

    static let helperPath = "/usr/local/libexec/skrepa-ctl"
    static let installedSingboxPath = "/usr/local/libexec/skrepa-singbox"
    static let installedBuilderPath = "/usr/local/libexec/skrepa-builder"
    static let clashBaseURL = "http://127.0.0.1:9090"

    static var appBundlePath: String {
        Bundle.main.bundlePath
    }

    static var bundledInstallScript: String? {
        Bundle.main.resourceURL?.appendingPathComponent("scripts/install-system.sh").path
    }

    static var bundledUpdateScript: String? {
        Bundle.main.resourceURL?.appendingPathComponent("scripts/update-rulesets.sh").path
    }

    static var bundledTestScript: String? {
        Bundle.main.resourceURL?.appendingPathComponent("scripts/test-transports.sh").path
    }

    static var resolvedSingboxBinary: String {
        let fm = FileManager.default
        if fm.isExecutableFile(atPath: installedSingboxPath) { return installedSingboxPath }
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("bin/sing-box").path,
           fm.isExecutableFile(atPath: bundled) {
            return bundled
        }
        return "/opt/homebrew/bin/sing-box"
    }
}

// MARK: - System Helper Status

struct CtlStatus: Codable, Equatable {
    var vpnRunning: Bool = false
    var pid: Int = 0
    var killSwitchEnabled: Bool = false
    var pfAnchorLoaded: Bool = false
    var clashApiUp: Bool = false
    var activeInterface: String = "en0"
    var networkService: String = "Wi-Fi"
    var directDns: String = ""

    enum CodingKeys: String, CodingKey {
        case vpnRunning = "vpn_running"
        case pid
        case killSwitchEnabled = "killswitch_enabled"
        case pfAnchorLoaded = "pf_anchor_loaded"
        case clashApiUp = "clash_api_up"
        case activeInterface = "active_interface"
        case networkService = "network_service"
        case directDns = "direct_dns"
    }
}

// MARK: - VPN Rules (vpn-rules.json)

struct VpnRulesConfig: Codable, Equatable {
    var comment: String?
    var vpnDomains: [String]
    var vpnDomainSuffixes: [String]
    var vpnDomainKeywords: [String]
    var vpnIpCidrs: [String]
    var vpnProcessNames: [String]
    var directDomainSuffixes: [String]
    var directIpCidrs: [String]
    var enabledRuleSets: [String]

    enum CodingKeys: String, CodingKey {
        case comment = "_comment"
        case vpnDomains = "vpn_domains"
        case vpnDomainSuffixes = "vpn_domain_suffixes"
        case vpnDomainKeywords = "vpn_domain_keywords"
        case vpnIpCidrs = "vpn_ip_cidrs"
        case vpnProcessNames = "vpn_process_names"
        case directDomainSuffixes = "direct_domain_suffixes"
        case directIpCidrs = "direct_ip_cidrs"
        case enabledRuleSets = "enabled_rule_sets"
    }

    init(
        comment: String? = "Редактируемый список сайтов, IP и приложений, которые ВСЕГДА идут через VPN. Всё остальное идёт напрямую через провайдера.",
        vpnDomains: [String] = [],
        vpnDomainSuffixes: [String] = [],
        vpnDomainKeywords: [String] = [],
        vpnIpCidrs: [String] = [],
        vpnProcessNames: [String] = [],
        directDomainSuffixes: [String] = [],
        directIpCidrs: [String] = [],
        enabledRuleSets: [String] = []
    ) {
        self.comment = comment
        self.vpnDomains = vpnDomains
        self.vpnDomainSuffixes = vpnDomainSuffixes
        self.vpnDomainKeywords = vpnDomainKeywords
        self.vpnIpCidrs = vpnIpCidrs
        self.vpnProcessNames = vpnProcessNames
        self.directDomainSuffixes = directDomainSuffixes
        self.directIpCidrs = directIpCidrs
        self.enabledRuleSets = enabledRuleSets
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        comment = try c.decodeIfPresent(String.self, forKey: .comment)
        vpnDomains = try c.decodeIfPresent([String].self, forKey: .vpnDomains) ?? []
        vpnDomainSuffixes = try c.decodeIfPresent([String].self, forKey: .vpnDomainSuffixes) ?? []
        vpnDomainKeywords = try c.decodeIfPresent([String].self, forKey: .vpnDomainKeywords) ?? []
        vpnIpCidrs = try c.decodeIfPresent([String].self, forKey: .vpnIpCidrs) ?? []
        vpnProcessNames = try c.decodeIfPresent([String].self, forKey: .vpnProcessNames) ?? []
        directDomainSuffixes = try c.decodeIfPresent([String].self, forKey: .directDomainSuffixes) ?? []
        directIpCidrs = try c.decodeIfPresent([String].self, forKey: .directIpCidrs) ?? []
        enabledRuleSets = try c.decodeIfPresent([String].self, forKey: .enabledRuleSets) ?? []
    }
}

// MARK: - Rule-Set Metadata Catalog

struct RuleSetMeta: Identifiable {
    let id: String
    let title: String
    let category: String
    let description: String
}

enum RuleSetCatalog {
    static let all: [RuleSetMeta] = [
        // ИИ-сервисы
        RuleSetMeta(id: "geosite-openai", title: "OpenAI / ChatGPT", category: "ИИ-сервисы", description: "Все домены ChatGPT, OpenAI API, oaistatic и CDN."),
        RuleSetMeta(id: "geosite-anthropic", title: "Anthropic / Claude", category: "ИИ-сервисы", description: "Claude.ai, Anthropic API и служебные домены."),
        RuleSetMeta(id: "geosite-category-ai", title: "Прочие ИИ-сервисы", category: "ИИ-сервисы", description: "Gemini, Perplexity, Midjourney, HuggingFace, Cursor и др."),

        // Разработка
        RuleSetMeta(id: "geosite-github", title: "GitHub", category: "Разработка", description: "github.com, raw.githubusercontent.com, gist, ghcr и CDN."),
        RuleSetMeta(id: "geosite-docker", title: "Docker Hub", category: "Разработка", description: "Реестр образов Docker (hub.docker.com, registry-1.docker.io)."),
        RuleSetMeta(id: "geosite-jetbrains", title: "JetBrains", category: "Разработка", description: "Лицензии, плагины и обновления IDE JetBrains."),
        RuleSetMeta(id: "geosite-google", title: "Google (поиск, API, Gemini)", category: "Разработка", description: "Google сервисы, Gemini, AI Studio, Google Cloud и API."),

        // Соцсети, мессенджеры и медиа
        RuleSetMeta(id: "geosite-youtube", title: "YouTube", category: "Соцсети и медиа", description: "youtube.com, googlevideo.com, ytimg.com — стабильное видео без замедления."),
        RuleSetMeta(id: "geosite-telegram", title: "Telegram (домены)", category: "Соцсети и медиа", description: "t.me, telegram.org и веб-клиенты Telegram."),
        RuleSetMeta(id: "geoip-telegram", title: "Telegram (IP-подсети)", category: "Соцсети и медиа", description: "Прямые IP-диапазоны дата-центров Telegram (нужно для нативного приложения)."),
        RuleSetMeta(id: "geosite-instagram", title: "Instagram", category: "Соцсети и медиа", description: "Домены и медиа-CDN Instagram."),
        RuleSetMeta(id: "geosite-facebook", title: "Facebook / Meta", category: "Соцсети и медиа", description: "Facebook, Meta и связанные CDN."),
        RuleSetMeta(id: "geosite-twitter", title: "X / Twitter", category: "Соцсети и медиа", description: "x.com, twitter.com, twimg.com."),
        RuleSetMeta(id: "geosite-discord", title: "Discord", category: "Соцсети и медиа", description: "Домены, голос и медиа-серверы Discord."),
        RuleSetMeta(id: "geosite-reddit", title: "Reddit", category: "Соцсети и медиа", description: "reddit.com, redd.it, redditstatic, redditmedia."),
        RuleSetMeta(id: "geosite-spotify", title: "Spotify", category: "Соцсети и медиа", description: "Музыка и авторизация Spotify."),
        RuleSetMeta(id: "geosite-netflix", title: "Netflix", category: "Соцсети и медиа", description: "Netflix и fast.com."),

        // Продуктивность
        RuleSetMeta(id: "geosite-notion", title: "Notion", category: "Продуктивность", description: "Notion и его CDN-файлы."),
        RuleSetMeta(id: "geosite-figma", title: "Figma", category: "Продуктивность", description: "Figma, плагины и синхронизация макетов."),

        // Блокировки РФ
        RuleSetMeta(id: "refilter-domains", title: "Re:filter — заблокированные домены РФ", category: "База блокировок РФ", description: "Сообщество Re:filter: тысячи доменов, заблокированных РКН и ТСПУ."),
        RuleSetMeta(id: "refilter-ips", title: "Re:filter — заблокированные IP РФ", category: "База блокировок РФ", description: "IP-подсети сервисов, заблокированных в РФ по IP."),
    ]

    static let categories: [String] = [
        "ИИ-сервисы",
        "Разработка",
        "Соцсети и медиа",
        "Продуктивность",
        "База блокировок РФ",
    ]
}

// MARK: - Server Profiles (secrets/profiles.json)

enum ServerProtocol: String, CaseIterable, Identifiable, Codable {
    case hysteria2 = "hysteria2"
    case anytls = "anytls"
    case vlessHttpUpgrade = "vless_httpupgrade"
    case vlessReality = "vless_reality"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .hysteria2: return "Hysteria 2 (UDP + прыжки портов)"
        case .anytls: return "AnyTLS (TCP 443 с паддингом)"
        case .vlessHttpUpgrade: return "VLESS + HTTPUpgrade (CDN)"
        case .vlessReality: return "VLESS + REALITY (TCP 443)"
        }
    }

    var shortBadge: String {
        switch self {
        case .hysteria2: return "HY2"
        case .anytls: return "AnyTLS"
        case .vlessHttpUpgrade: return "VLESS CDN"
        case .vlessReality: return "REALITY"
        }
    }

    var description: String {
        switch self {
        case .hysteria2:
            return "Быстрый UDP-протокол со сменой портов. Лучше всего обходит блокировки."
        case .anytls:
            return "TCP 443 с защитой от анализа пакетов. Запасной вариант, если режут UDP."
        case .vlessHttpUpgrade:
            return "Работает через CDN (Cloudflare). Запасной канал, если заблокируют IP сервера."
        case .vlessReality:
            return "VLESS + REALITY на TCP 443. Требует Public Key и Short ID."
        }
    }
}

struct ServerProfile: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var protocolType: String
    var enabled: Bool
    var server: String
    var serverPort: Int
    var serverPorts: String
    var hopInterval: String
    var sni: String
    var transportHost: String
    var password: String
    var obfsPassword: String
    var uuid: String
    var path: String
    var upMbps: Int
    var downMbps: Int
    var fingerprint: String
    var realityPublicKey: String
    var realityShortId: String
    var notes: String

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case protocolType = "protocol"
        case enabled
        case server
        case serverPort = "server_port"
        case serverPorts = "server_ports"
        case hopInterval = "hop_interval"
        case sni
        case transportHost = "transport_host"
        case password
        case obfsPassword = "obfs_password"
        case uuid
        case path
        case upMbps = "up_mbps"
        case downMbps = "down_mbps"
        case fingerprint
        case realityPublicKey = "reality_public_key"
        case realityShortId = "reality_short_id"
        case notes
    }

    var parsedProtocol: ServerProtocol {
        ServerProtocol(rawValue: protocolType) ?? .hysteria2
    }

    static func empty(protocolType: ServerProtocol = .hysteria2) -> ServerProfile {
        let shortId = "srv-\(Int.random(in: 1000...9999))"
        return ServerProfile(
            id: shortId,
            name: "Новый сервер",
            protocolType: protocolType.rawValue,
            enabled: true,
            server: "",
            serverPort: 443,
            serverPorts: protocolType == .hysteria2 ? "20000:40000" : "",
            hopInterval: "30s",
            sni: "",
            transportHost: "",
            password: "",
            obfsPassword: "",
            uuid: "",
            path: "/",
            upMbps: protocolType == .hysteria2 ? 100 : 0,
            downMbps: protocolType == .hysteria2 ? 100 : 0,
            fingerprint: "chrome",
            realityPublicKey: "",
            realityShortId: "",
            notes: ""
        )
    }

    init(
        id: String, name: String, protocolType: String, enabled: Bool, server: String,
        serverPort: Int, serverPorts: String, hopInterval: String, sni: String,
        transportHost: String = "",
        password: String, obfsPassword: String, uuid: String, path: String,
        upMbps: Int, downMbps: Int, fingerprint: String,
        realityPublicKey: String, realityShortId: String, notes: String
    ) {
        self.id = id
        self.name = name
        self.protocolType = protocolType
        self.enabled = enabled
        self.server = server
        self.serverPort = serverPort
        self.serverPorts = serverPorts
        self.hopInterval = hopInterval
        self.sni = sni
        self.transportHost = transportHost
        self.password = password
        self.obfsPassword = obfsPassword
        self.uuid = uuid
        self.path = path
        self.upMbps = upMbps
        self.downMbps = downMbps
        self.fingerprint = fingerprint
        self.realityPublicKey = realityPublicKey
        self.realityShortId = realityShortId
        self.notes = notes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? id
        protocolType = try c.decodeIfPresent(String.self, forKey: .protocolType) ?? "hysteria2"
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        server = try c.decodeIfPresent(String.self, forKey: .server) ?? ""
        serverPort = try c.decodeIfPresent(Int.self, forKey: .serverPort) ?? 443
        serverPorts = try c.decodeIfPresent(String.self, forKey: .serverPorts) ?? ""
        hopInterval = try c.decodeIfPresent(String.self, forKey: .hopInterval) ?? "30s"
        sni = try c.decodeIfPresent(String.self, forKey: .sni) ?? ""
        transportHost = try c.decodeIfPresent(String.self, forKey: .transportHost) ?? ""
        password = try c.decodeIfPresent(String.self, forKey: .password) ?? ""
        obfsPassword = try c.decodeIfPresent(String.self, forKey: .obfsPassword) ?? ""
        uuid = try c.decodeIfPresent(String.self, forKey: .uuid) ?? ""
        path = try c.decodeIfPresent(String.self, forKey: .path) ?? ""
        upMbps = try c.decodeIfPresent(Int.self, forKey: .upMbps) ?? 0
        downMbps = try c.decodeIfPresent(Int.self, forKey: .downMbps) ?? 0
        fingerprint = try c.decodeIfPresent(String.self, forKey: .fingerprint) ?? "chrome"
        realityPublicKey = try c.decodeIfPresent(String.self, forKey: .realityPublicKey) ?? ""
        realityShortId = try c.decodeIfPresent(String.self, forKey: .realityShortId) ?? ""
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
    }
}

struct ProfilesFile: Codable, Equatable {
    var defaultProfileId: String
    var profiles: [ServerProfile]

    enum CodingKeys: String, CodingKey {
        case defaultProfileId = "default_profile_id"
        case profiles
    }
}

// MARK: - Clash API Models

struct ClashProxyGroup: Codable {
    var name: String
    var now: String?
    var all: [String]?
}

struct ClashConnectionsResponse: Codable {
    var downloadTotal: Int64?
    var uploadTotal: Int64?
    var connections: [ClashConnection]?
}

struct ClashConnection: Codable, Identifiable {
    var id: String
    var metadata: ClashMetadata
    var upload: Int64
    var download: Int64
    var start: String
    var chains: [String]
    var rule: String
    var rulePayload: String

    var displayHost: String {
        if !metadata.host.isEmpty { return metadata.host }
        if !metadata.destinationIP.isEmpty { return metadata.destinationIP }
        return "—"
    }

    var isDirect: Bool {
        chains.contains("direct")
    }

    var primaryChain: String {
        chains.first ?? "direct"
    }

    var processDisplay: String {
        if let path = metadata.processPath, !path.isEmpty {
            return URL(fileURLWithPath: path).lastPathComponent
        }
        return "система"
    }
}

struct ClashMetadata: Codable {
    var network: String
    var type: String
    var sourceIP: String
    var destinationIP: String
    var sourcePort: String
    var destinationPort: String
    var host: String
    var processPath: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        network = try c.decodeIfPresent(String.self, forKey: .network) ?? ""
        type = try c.decodeIfPresent(String.self, forKey: .type) ?? ""
        sourceIP = try c.decodeIfPresent(String.self, forKey: .sourceIP) ?? ""
        destinationIP = try c.decodeIfPresent(String.self, forKey: .destinationIP) ?? ""
        sourcePort = try c.decodeIfPresent(String.self, forKey: .sourcePort) ?? ""
        destinationPort = try c.decodeIfPresent(String.self, forKey: .destinationPort) ?? ""
        host = try c.decodeIfPresent(String.self, forKey: .host) ?? ""
        processPath = try c.decodeIfPresent(String.self, forKey: .processPath)
    }
}

// MARK: - IP Check Model

struct IpCheckResult: Equatable {
    var ip: String
    var country: String
    var city: String
    var isp: String
    var asn: String
    var isHosting: Bool
    var isProxy: Bool
    var checkedAt: Date
}

// MARK: - URI Importer (hy2://, vless://, anytls://)

enum URIImportError: LocalizedError {
    case unsupportedScheme
    case invalidURL
    case missingHost
    case unsupportedVlessMode

    var errorDescription: String? {
        switch self {
        case .unsupportedScheme:
            return "Поддерживаются ссылки hy2://, hysteria2://, vless:// и anytls://."
        case .invalidURL:
            return "Не удалось разобрать ссылку. Проверь, что она скопирована целиком."
        case .missingHost:
            return "В ссылке не найден адрес сервера."
        case .unsupportedVlessMode:
            return "Поддерживаются только VLESS + REALITY и VLESS + HTTPUpgrade/WS."
        }
    }
}

enum URIParser {
    static func parse(_ raw: String) throws -> ServerProfile {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let comps = URLComponents(string: trimmed),
              let scheme = comps.scheme?.lowercased() else {
            throw URIImportError.invalidURL
        }
        guard let host = comps.host, !host.isEmpty else {
            throw URIImportError.missingHost
        }

        let query = Dictionary(
            (comps.queryItems ?? []).map { ($0.name.lowercased(), $0.value ?? "") },
            uniquingKeysWith: { first, _ in first }
        )

        let fragmentName = comps.fragment?.removingPercentEncoding?.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = (fragmentName?.isEmpty == false ? fragmentName! : host)
        let slug = makeSlug(from: title)
        let port = comps.port ?? 443
        let user = comps.user?.removingPercentEncoding ?? ""

        switch scheme {
        case "hy2", "hysteria2":
            let mport = query["mport"]?.replacingOccurrences(of: "-", with: ":") ?? ""
            var p = ServerProfile.empty(protocolType: .hysteria2)
            p.id = slug
            p.name = title
            p.server = host
            p.serverPort = port
            p.serverPorts = mport
            p.sni = query["sni"] ?? host
            p.password = user
            p.obfsPassword = query["obfs-password"] ?? ""
            p.upMbps = Int(query["upmbps"] ?? "") ?? 100
            p.downMbps = Int(query["downmbps"] ?? "") ?? 100
            p.notes = "Импортировано из URI"
            return p

        case "anytls":
            var p = ServerProfile.empty(protocolType: .anytls)
            p.id = slug
            p.name = title
            p.server = host
            p.serverPort = port
            p.sni = query["sni"] ?? host
            p.password = user
            p.fingerprint = query["fp"] ?? "chrome"
            p.notes = "Импортировано из URI"
            return p

        case "vless":
            let security = (query["security"] ?? "").lowercased()
            let netType = (query["type"] ?? "tcp").lowercased()
            if security == "reality" {
                var p = ServerProfile.empty(protocolType: .vlessReality)
                p.id = slug
                p.name = title
                p.server = host
                p.serverPort = port
                p.uuid = user
                p.sni = query["sni"] ?? host
                p.fingerprint = query["fp"] ?? "chrome"
                p.realityPublicKey = query["pbk"] ?? ""
                p.realityShortId = query["sid"] ?? ""
                p.notes = "Импортировано из VLESS REALITY URI"
                return p
            } else if netType == "httpupgrade" || netType == "ws" {
                var p = ServerProfile.empty(protocolType: .vlessHttpUpgrade)
                p.id = slug
                p.name = title
                p.server = host
                p.serverPort = port
                p.uuid = user
                let sniVal = query["sni"] ?? ""
                let hostVal = query["host"] ?? ""
                p.sni = !sniVal.isEmpty ? sniVal : (!hostVal.isEmpty ? hostVal : host)
                p.transportHost = !hostVal.isEmpty ? hostVal : p.sni
                p.path = (query["path"] ?? "/").removingPercentEncoding ?? "/"
                p.fingerprint = query["fp"] ?? "chrome"
                p.notes = "Импортировано из VLESS HTTPUpgrade URI"
                return p
            } else {
                throw URIImportError.unsupportedVlessMode
            }

        default:
            throw URIImportError.unsupportedScheme
        }
    }

    static let reservedTags: Set<String> = ["proxy-select", "proxy-auto", "direct"]

    static func makeSlug(from text: String) -> String {
        makeUniqueSlug(from: text, existingIds: [])
    }

    static func makeUniqueSlug(from text: String, existingIds: Set<String>) -> String {
        let allowed = text.lowercased().map { ch -> Character in
            (ch.isASCII && (ch.isLetter || ch.isNumber)) ? ch : "-"
        }
        let collapsed = String(allowed)
            .split(separator: "-")
            .joined(separator: "-")
        let base = collapsed.isEmpty ? "server" : String(collapsed.prefix(20))
        let blocked = existingIds.union(reservedTags)
        for _ in 0..<64 {
            let cand = "\(base)-\(Int.random(in: 100...999))"
            if !blocked.contains(cand) {
                return cand
            }
        }
        return "\(base)-\(UUID().uuidString.prefix(8).lowercased())"
    }
}

// MARK: - Formatting helpers

enum Formatters {
    static func bytes(_ count: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .binary
        return formatter.string(fromByteCount: count)
    }

    static func normalizeDomain(_ input: String) -> String {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let schemeRange = s.range(of: "://") {
            s = String(s[schemeRange.upperBound...])
        }
        if let at = s.lastIndex(of: "@") {
            s = String(s[s.index(after: at)...])
        }
        if let slash = s.firstIndex(of: "/") {
            s = String(s[..<slash])
        }
        if let colon = s.firstIndex(of: ":") {
            s = String(s[..<colon])
        }
        while s.hasPrefix(".") { s.removeFirst() }
        if s.hasPrefix("www.") {
            s = String(s.dropFirst(4))
        }
        return s
    }

    /// Parses IPv4 / IPv6 address or CIDR (also accepts `ip:port`, `[ipv6]:port`, `http://ip:port/path`, `user@ip`)
    /// and returns a normalized CIDR string (e.g. `38.7.145.241/32`, `38.7.145.0/24`, `2001:db8::1/128`),
    /// or `nil` if the input is not an IP address or CIDR.
    static func normalizeIPOrCIDR(_ input: String) -> String? {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }

        // Strip scheme (http://, ssh://, etc.)
        if let schemeRange = s.range(of: "://") {
            s = String(s[schemeRange.upperBound...])
        }
        // Strip userinfo (root@38.7.145.241)
        if let at = s.lastIndex(of: "@") {
            s = String(s[s.index(after: at)...])
        }

        // Handle explicit CIDR suffix first (e.g. 38.7.145.0/24 or 2001:db8::/32)
        if let slashIdx = s.firstIndex(of: "/") {
            let hostPart = String(s[..<slashIdx])
            let rest = String(s[s.index(after: slashIdx)...])
            if let prefix = Int(rest) {
                if let ip4 = canonicalIPv4(hostPart), (0...32).contains(prefix) {
                    return "\(ip4)/\(prefix)"
                }
                let unbracketed = hostPart.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
                if let ip6 = canonicalIPv6(unbracketed), (0...128).contains(prefix) {
                    return "\(ip6)/\(prefix)"
                }
            }
            // Otherwise it might be a URL path like http://38.7.145.241:8080/login
            s = hostPart
        }

        // Bracketed IPv6 with optional :port, e.g. [2001:db8::1]:443
        if s.hasPrefix("["), let closeBracket = s.firstIndex(of: "]") {
            let inside = String(s[s.index(after: s.startIndex)..<closeBracket])
            if let ip6 = canonicalIPv6(inside) {
                return "\(ip6)/128"
            }
            return nil
        }

        // Plain IPv4
        if let ip4 = canonicalIPv4(s) {
            return "\(ip4)/32"
        }

        // Plain IPv6
        if let ip6 = canonicalIPv6(s) {
            return "\(ip6)/128"
        }

        // IPv4:port
        if let colon = s.lastIndex(of: ":"), s.firstIndex(of: ":") == colon {
            let hostPart = String(s[..<colon])
            let portPart = String(s[s.index(after: colon)...])
            if Int(portPart) != nil, let ip4 = canonicalIPv4(hostPart) {
                return "\(ip4)/32"
            }
        }

        return nil
    }

    static func isValidIP(_ s: String) -> Bool {
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return canonicalIPv4(trimmed) != nil || canonicalIPv6(trimmed) != nil
    }

    private static func canonicalIPv4(_ s: String) -> String? {
        var addr = in_addr()
        guard s.withCString({ inet_pton(AF_INET, $0, &addr) }) == 1 else { return nil }
        var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        guard inet_ntop(AF_INET, &addr, &buf, socklen_t(INET_ADDRSTRLEN)) != nil else { return nil }
        return String(cString: buf)
    }

    private static func canonicalIPv6(_ s: String) -> String? {
        var addr = in6_addr()
        guard s.withCString({ inet_pton(AF_INET6, $0, &addr) }) == 1 else { return nil }
        var buf = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        guard inet_ntop(AF_INET6, &addr, &buf, socklen_t(INET6_ADDRSTRLEN)) != nil else { return nil }
        return String(cString: buf)
    }

    /// Suggests the registrable root domain (e.g. `api.sub.example.com` -> `example.com`)
    static func suggestedRootDomain(_ host: String) -> String {
        if let cidr = normalizeIPOrCIDR(host) {
            return cidr
        }
        let clean = normalizeDomain(host)
        let parts = clean.split(separator: ".")
        if parts.count <= 2 { return clean }
        // Handle common 2-level ccTLDs like co.uk, com.au
        let lastTwo = parts.suffix(2).joined(separator: ".")
        let twoLevel = Set(["co.uk", "org.uk", "com.au", "com.br", "co.jp", "com.tr", "com.ua"])
        if twoLevel.contains(lastTwo), parts.count >= 3 {
            return parts.suffix(3).joined(separator: ".")
        }
        return parts.suffix(2).joined(separator: ".")
    }
}
