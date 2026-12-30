import Foundation

/// Generates validated sing-box 1.14 client-config.json and client-socks-test.json
/// purely in Swift (zero Python dependency) and initializes ~/Library/Application Support/SkrepaTunnel.
enum ConfigBuilder {
    static let domainRuleSetTags: Set<String> = [
        "geosite-openai", "geosite-anthropic", "geosite-category-ai",
        "geosite-google", "geosite-youtube", "geosite-github",
        "geosite-telegram", "geosite-instagram", "geosite-facebook",
        "geosite-twitter", "geosite-discord", "geosite-reddit",
        "geosite-notion", "geosite-figma", "geosite-spotify",
        "geosite-netflix", "geosite-docker", "geosite-jetbrains",
        "refilter-domains",
    ]

    static let allKnownRuleSetTags: Set<String> = domainRuleSetTags.union([
        "geoip-telegram", "refilter-ips",
    ])

    /// Ensures ~/Library/Application Support/SkrepaTunnel exists with default rules, .srs files,
    /// an auto-generated clash_secret, and an empty profiles.json (if not yet present).
    static func bootstrapDataDirectory(at dataDir: String = AppPaths.dataDir) {
        let fm = FileManager.default
        let secretsDir = "\(dataDir)/secrets"
        let rulesetsDir = "\(dataDir)/rulesets"
        let cacheDir = "\(dataDir)/cache"

        try? fm.createDirectory(atPath: dataDir, withIntermediateDirectories: true)
        try? fm.createDirectory(atPath: secretsDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? fm.createDirectory(atPath: rulesetsDir, withIntermediateDirectories: true)
        try? fm.createDirectory(atPath: cacheDir, withIntermediateDirectories: true)

        // 1. Copy starter vpn-rules.json from bundle if missing
        let rulesPath = "\(dataDir)/vpn-rules.json"
        if !fm.fileExists(atPath: rulesPath) {
            if let bundledRules = Bundle.main.path(forResource: "vpn-rules", ofType: "json", inDirectory: "defaults") {
                try? fm.copyItem(atPath: bundledRules, toPath: rulesPath)
            } else {
                let defaultRules = VpnRulesConfig(
                    vpnDomains: [],
                    vpnDomainSuffixes: [
                        "openai.com", "chatgpt.com", "claude.ai", "anthropic.com",
                        "github.com", "youtube.com", "reddit.com", "t.me", "telegram.org",
                        "ipify.org", "ipinfo.io", "ip-api.com", "cleanip.io", "speedtest.net", "ooklaserver.net",
                    ],
                    vpnDomainKeywords: ["speedtest"],
                    vpnIpCidrs: [
                        "91.108.4.0/22", "91.108.8.0/22", "91.108.12.0/22",
                        "91.108.16.0/22", "91.108.20.0/22", "91.108.56.0/22", "149.154.160.0/20",
                    ],
                    vpnProcessNames: ["Telegram"],
                    directDomainSuffixes: [],
                    enabledRuleSets: RuleSetCatalog.all.map(\.id)
                )
                let enc = JSONEncoder()
                enc.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
                if var d = try? enc.encode(defaultRules) {
                    d.append(0x0A)
                    try? d.write(to: URL(fileURLWithPath: rulesPath), options: .atomic)
                }
            }
        }

        // 2. Copy bundled .srs files if missing
        if let bundledRulesets = Bundle.main.resourceURL?.appendingPathComponent("rulesets").path,
           let items = try? fm.contentsOfDirectory(atPath: bundledRulesets) {
            for file in items where file.hasSuffix(".srs") {
                let dst = "\(rulesetsDir)/\(file)"
                if !fm.fileExists(atPath: dst) {
                    try? fm.copyItem(atPath: "\(bundledRulesets)/\(file)", toPath: dst)
                }
            }
        }

        // 3. Create server-secrets.json with random clash_secret if missing
        let secretsPath = "\(secretsDir)/server-secrets.json"
        if !fm.fileExists(atPath: secretsPath) {
            let secret = randomHex(byteCount: 24)
            let obj: [String: String] = ["clash_secret": secret]
            try? writeSecretJSON(obj, to: secretsPath)
        }

        // 4. Create empty profiles.json if missing (zero hardcoded personal servers!)
        let profilesPath = "\(secretsDir)/profiles.json"
        if !fm.fileExists(atPath: profilesPath) {
            let empty = ProfilesFile(defaultProfileId: "", profiles: [])
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
            if var data = try? enc.encode(empty) {
                data.append(0x0A)
                try? writeSecretData(data, to: profilesPath)
            }
        }
    }

    static func randomHex(byteCount: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        _ = SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Build sing-box 1.14 configs

    static func buildConfigs(
        dataDir: String = AppPaths.dataDir,
        directDnsIP: String? = nil,
        singboxPath: String = AppPaths.resolvedSingboxBinary,
        outClientOverride: String? = nil,
        outTestOverride: String? = nil,
        cacheDbOverride: String? = nil
    ) throws -> (profilesCount: Int, ruleSetsCount: Int) {
        let fm = FileManager.default
        let profilesPath = "\(dataDir)/secrets/profiles.json"
        let secretsPath = "\(dataDir)/secrets/server-secrets.json"
        let rulesPath = "\(dataDir)/vpn-rules.json"
        let rulesetsDir = "\(dataDir)/rulesets"
        let cacheDbPath = (cacheDbOverride?.isEmpty == false) ? cacheDbOverride! : "\(dataDir)/cache/sing-box-cache.db"
        let outClient = (outClientOverride?.isEmpty == false) ? outClientOverride! : "\(dataDir)/secrets/client-config.json"
        let outTest = (outTestOverride?.isEmpty == false) ? outTestOverride! : "\(dataDir)/secrets/client-socks-test.json"

        let profilesData = try Data(contentsOf: URL(fileURLWithPath: profilesPath))
        let profilesFile = try JSONDecoder().decode(ProfilesFile.self, from: profilesData)

        let rulesData = try Data(contentsOf: URL(fileURLWithPath: rulesPath))
        let rules = try JSONDecoder().decode(VpnRulesConfig.self, from: rulesData)

        var clashSecret = ""
        if let secData = try? Data(contentsOf: URL(fileURLWithPath: secretsPath)),
           let secObj = try? JSONSerialization.jsonObject(with: secData) as? [String: Any],
           let s = secObj["clash_secret"] as? String {
            clashSecret = s
        }

        let enabled = profilesFile.profiles.filter(\.enabled)
        guard !enabled.isEmpty else {
            throw NSError(domain: "SkrepaTunnel", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Нет включённых серверов. Добавь сервер во вкладке «Серверы»."
            ])
        }

        let profileObs = try enabled.map { try profileToOutbound($0) }
        let tags = enabled.map(\.id)
        let defaultTag = tags.contains(profilesFile.defaultProfileId) ? profilesFile.defaultProfileId : tags[0]

        var outbounds: [[String: Any]] = [
            [
                "type": "selector",
                "tag": "proxy-select",
                "outbounds": tags + ["proxy-auto", "direct"],
                "default": defaultTag,
            ],
            [
                "type": "urltest",
                "tag": "proxy-auto",
                "outbounds": tags,
                "url": "https://www.gstatic.com/generate_204",
                "interval": "2m",
                "tolerance": 120,
            ],
        ]
        outbounds.append(contentsOf: profileObs)
        outbounds.append(["type": "direct", "tag": "direct"])

        // Local .srs rule-sets
        var ruleSets: [[String: Any]] = []
        var domainSetTags: [String] = []
        var allSetTags: [String] = []

        for tag in rules.enabledRuleSets where allKnownRuleSetTags.contains(tag) {
            let localPath = "\(rulesetsDir)/\(tag).srs"
            if fm.fileExists(atPath: localPath) {
                ruleSets.append([
                    "tag": tag,
                    "type": "local",
                    "format": "binary",
                    "path": localPath,
                ])
                allSetTags.append(tag)
                if domainRuleSetTags.contains(tag) {
                    domainSetTags.append(tag)
                }
            }
        }

        // Separate domains from any IPs/CIDRs (auto-migrates bare IPs even if saved in domain lists)
        func appendUnique(_ item: String, to list: inout [String]) {
            if !list.contains(item) { list.append(item) }
        }

        var effectiveDirectDomains: [String] = []
        var effectiveDirectIpCidrs: [String] = []
        for entry in rules.directIpCidrs {
            if let cidr = Formatters.normalizeIPOrCIDR(entry) {
                appendUnique(cidr, to: &effectiveDirectIpCidrs)
            }
        }
        for entry in rules.directDomainSuffixes {
            if let cidr = Formatters.normalizeIPOrCIDR(entry) {
                appendUnique(cidr, to: &effectiveDirectIpCidrs)
            } else {
                let dom = Formatters.normalizeDomain(entry)
                if !dom.isEmpty { appendUnique(dom, to: &effectiveDirectDomains) }
            }
        }

        var effectiveVpnDomains: [String] = []
        var effectiveVpnDomainSuffixes: [String] = []
        var effectiveVpnIpCidrs: [String] = []
        for entry in rules.vpnIpCidrs {
            if let cidr = Formatters.normalizeIPOrCIDR(entry) {
                appendUnique(cidr, to: &effectiveVpnIpCidrs)
            }
        }
        for entry in rules.vpnDomains {
            if let cidr = Formatters.normalizeIPOrCIDR(entry) {
                appendUnique(cidr, to: &effectiveVpnIpCidrs)
            } else {
                let dom = Formatters.normalizeDomain(entry)
                if !dom.isEmpty { appendUnique(dom, to: &effectiveVpnDomains) }
            }
        }
        for entry in rules.vpnDomainSuffixes {
            if let cidr = Formatters.normalizeIPOrCIDR(entry) {
                appendUnique(cidr, to: &effectiveVpnIpCidrs)
            } else {
                let dom = Formatters.normalizeDomain(entry)
                if !dom.isEmpty { appendUnique(dom, to: &effectiveVpnDomainSuffixes) }
            }
        }

        // DNS rules
        var dnsRules: [[String: Any]] = []
        if !effectiveDirectDomains.isEmpty {
            dnsRules.append(["domain_suffix": effectiveDirectDomains, "server": "dns-direct"])
        }
        if !effectiveVpnDomains.isEmpty || !effectiveVpnDomainSuffixes.isEmpty || !rules.vpnDomainKeywords.isEmpty {
            var r: [String: Any] = ["server": "dns-vpn"]
            if !effectiveVpnDomains.isEmpty { r["domain"] = effectiveVpnDomains }
            if !effectiveVpnDomainSuffixes.isEmpty { r["domain_suffix"] = effectiveVpnDomainSuffixes }
            if !rules.vpnDomainKeywords.isEmpty { r["domain_keyword"] = rules.vpnDomainKeywords }
            dnsRules.append(r)
        }
        if !rules.vpnProcessNames.isEmpty {
            dnsRules.append(["process_name": rules.vpnProcessNames, "server": "dns-vpn"])
        }
        if !domainSetTags.isEmpty {
            dnsRules.append(["rule_set": domainSetTags, "server": "dns-vpn"])
        }

        // Route rules
        var routeRules: [[String: Any]] = [
            ["port": 53, "action": "hijack-dns"],
            ["ip_is_private": true, "outbound": "direct"],
            ["action": "sniff", "timeout": "100ms"],
        ]

        if !effectiveDirectDomains.isEmpty {
            routeRules.append(["domain_suffix": effectiveDirectDomains, "outbound": "direct"])
        }
        if !effectiveDirectIpCidrs.isEmpty {
            routeRules.append(["ip_cidr": effectiveDirectIpCidrs, "outbound": "direct"])
        }

        // Reject QUIC (UDP 443) only for VPN-bound targets so direct sites retain HTTP/3
        if !effectiveVpnDomains.isEmpty || !effectiveVpnDomainSuffixes.isEmpty || !rules.vpnDomainKeywords.isEmpty {
            var q: [String: Any] = ["network": "udp", "port": 443, "action": "reject"]
            if !effectiveVpnDomains.isEmpty { q["domain"] = effectiveVpnDomains }
            if !effectiveVpnDomainSuffixes.isEmpty { q["domain_suffix"] = effectiveVpnDomainSuffixes }
            if !rules.vpnDomainKeywords.isEmpty { q["domain_keyword"] = rules.vpnDomainKeywords }
            routeRules.append(q)
        }
        if !effectiveVpnIpCidrs.isEmpty {
            routeRules.append(["network": "udp", "port": 443, "ip_cidr": effectiveVpnIpCidrs, "action": "reject"])
        }
        if !rules.vpnProcessNames.isEmpty {
            routeRules.append(["network": "udp", "port": 443, "process_name": rules.vpnProcessNames, "action": "reject"])
        }
        if !allSetTags.isEmpty {
            routeRules.append(["network": "udp", "port": 443, "rule_set": allSetTags, "action": "reject"])
        }

        if !effectiveVpnDomains.isEmpty || !effectiveVpnDomainSuffixes.isEmpty || !rules.vpnDomainKeywords.isEmpty {
            var m: [String: Any] = ["outbound": "proxy-select"]
            if !effectiveVpnDomains.isEmpty { m["domain"] = effectiveVpnDomains }
            if !effectiveVpnDomainSuffixes.isEmpty { m["domain_suffix"] = effectiveVpnDomainSuffixes }
            if !rules.vpnDomainKeywords.isEmpty { m["domain_keyword"] = rules.vpnDomainKeywords }
            routeRules.append(m)
        }
        if !effectiveVpnIpCidrs.isEmpty {
            routeRules.append(["ip_cidr": effectiveVpnIpCidrs, "outbound": "proxy-select"])
        }
        if !rules.vpnProcessNames.isEmpty {
            routeRules.append(["process_name": rules.vpnProcessNames, "outbound": "proxy-select"])
        }
        if !allSetTags.isEmpty {
            routeRules.append(["rule_set": allSetTags, "outbound": "proxy-select"])
        }

        let directDnsServer: [String: Any] = {
            if let ip = directDnsIP?.trimmingCharacters(in: .whitespacesAndNewlines), !ip.isEmpty {
                return ["tag": "dns-direct", "type": "udp", "server": ip]
            }
            return ["tag": "dns-direct", "type": "dhcp"]
        }()

        let clientCfg: [String: Any] = [
            "log": ["level": "warn", "timestamp": true],
            "experimental": [
                "clash_api": [
                    "external_controller": "127.0.0.1:9090",
                    "secret": clashSecret,
                ],
                "cache_file": [
                    "enabled": true,
                    "path": cacheDbPath,
                ],
            ],
            "dns": [
                "servers": [
                    directDnsServer,
                    ["tag": "dns-vpn", "type": "udp", "server": "1.1.1.1", "detour": "proxy-select"],
                ],
                "rules": dnsRules,
                "final": "dns-direct",
                "strategy": "ipv4_only",
            ],
            "inbounds": [
                [
                    "type": "tun",
                    "tag": "tun-in",
                    "address": ["172.19.0.1/30"],
                    "auto_route": true,
                    "strict_route": true,
                    "stack": "system",
                ],
            ],
            "outbounds": outbounds,
            "route": [
                "rule_set": ruleSets,
                "rules": routeRules,
                "final": "direct",
                "auto_detect_interface": true,
                "default_domain_resolver": "dns-direct",
            ],
        ]

        // Non-TUN local SOCKS test config for up to first 6 profiles
        var testInbounds: [[String: Any]] = []
        var testRules: [[String: Any]] = []
        for (idx, tag) in tags.prefix(6).enumerated() {
            let inTag = "test-\(idx)"
            testInbounds.append([
                "type": "socks",
                "tag": inTag,
                "listen": "127.0.0.1",
                "listen_port": 10891 + idx,
            ])
            testRules.append(["inbound": [inTag], "outbound": tag])
        }

        let testCfg: [String: Any] = [
            "log": ["level": "warn", "timestamp": true],
            "dns": [
                "servers": [["tag": "dns-direct", "type": "local"]],
                "final": "dns-direct",
                "strategy": "ipv4_only",
            ],
            "inbounds": testInbounds,
            "outbounds": outbounds,
            "route": [
                "rules": testRules,
                "final": "direct",
                "default_domain_resolver": "dns-direct",
            ],
        ]

        try writeSecretJSON(clientCfg, to: outClient)
        try writeSecretJSON(testCfg, to: outTest)

        // Validate both configs with sing-box check (drain stderr BEFORE waitUntilExit to avoid pipe deadlock)
        if fm.isExecutableFile(atPath: singboxPath) {
            for (label, path) in [("client-config.json", outClient), ("client-socks-test.json", outTest)] {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: singboxPath)
                proc.arguments = ["check", "-c", path]
                let errPipe = Pipe()
                proc.standardError = errPipe
                proc.standardOutput = FileHandle.nullDevice
                try proc.run()
                let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                proc.waitUntilExit()
                if proc.terminationStatus != 0 {
                    let errStr = String(data: errData, encoding: .utf8) ?? ""
                    throw NSError(domain: "SkrepaTunnel", code: 2, userInfo: [
                        NSLocalizedDescriptionKey: "Ошибка проверки \(label): \(errStr)"
                    ])
                }
            }
        }

        return (tags.count, ruleSets.count)
    }

    private static func profileToOutbound(_ p: ServerProfile) throws -> [String: Any] {
        let fp = p.fingerprint.isEmpty ? "chrome" : p.fingerprint
        let sni = p.sni.isEmpty ? p.server : p.sni

        switch p.protocolType {
        case "hysteria2":
            var ob: [String: Any] = [
                "type": "hysteria2",
                "tag": p.id,
                "server": p.server,
                "password": p.password,
                "tls": ["enabled": true, "server_name": sni],
            ]
            let ports = p.serverPorts.trimmingCharacters(in: .whitespacesAndNewlines)
            if !ports.isEmpty {
                ob["server_ports"] = [ports]
                ob["hop_interval"] = p.hopInterval.isEmpty ? "30s" : p.hopInterval
            } else {
                ob["server_port"] = p.serverPort > 0 ? p.serverPort : 443
            }
            if p.upMbps > 0 { ob["up_mbps"] = p.upMbps }
            if p.downMbps > 0 { ob["down_mbps"] = p.downMbps }
            let obfs = p.obfsPassword.trimmingCharacters(in: .whitespacesAndNewlines)
            if !obfs.isEmpty {
                ob["obfs"] = ["type": "salamander", "password": obfs]
            }
            return ob

        case "anytls":
            return [
                "type": "anytls",
                "tag": p.id,
                "server": p.server,
                "server_port": p.serverPort > 0 ? p.serverPort : 443,
                "password": p.password,
                "idle_session_check_interval": "30s",
                "idle_session_timeout": "30s",
                "min_idle_session": 3,
                "tls": [
                    "enabled": true,
                    "server_name": sni,
                    "utls": ["enabled": true, "fingerprint": fp],
                ],
            ]

        case "vless_httpupgrade":
            let tHost = p.transportHost.trimmingCharacters(in: .whitespacesAndNewlines)
            return [
                "type": "vless",
                "tag": p.id,
                "server": p.server,
                "server_port": p.serverPort > 0 ? p.serverPort : 443,
                "uuid": p.uuid,
                "transport": [
                    "type": "httpupgrade",
                    "host": tHost.isEmpty ? sni : tHost,
                    "path": p.path.isEmpty ? "/" : p.path,
                ],
                "tls": [
                    "enabled": true,
                    "server_name": sni,
                    "alpn": ["http/1.1"],
                    "utls": ["enabled": true, "fingerprint": fp],
                ],
            ]

        case "vless_reality":
            return [
                "type": "vless",
                "tag": p.id,
                "server": p.server,
                "server_port": p.serverPort > 0 ? p.serverPort : 443,
                "uuid": p.uuid,
                "flow": "xtls-rprx-vision",
                "tls": [
                    "enabled": true,
                    "server_name": sni,
                    "utls": ["enabled": true, "fingerprint": fp],
                    "reality": [
                        "enabled": true,
                        "public_key": p.realityPublicKey,
                        "short_id": p.realityShortId,
                    ],
                ],
            ]

        default:
            throw NSError(domain: "SkrepaTunnel", code: 3, userInfo: [
                NSLocalizedDescriptionKey: "Неподдерживаемый протокол: \(p.protocolType)"
            ])
        }
    }

    private static func writeSecretJSON(_ obj: [String: Any], to path: String) throws {
        var data = try JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .withoutEscapingSlashes])
        data.append(0x0A)
        try writeSecretData(data, to: path)
    }

    /// Creates a temp file with mode 0600 from birth and atomically renames it into place (zero 0644 TOCTOU window).
    static func writeSecretData(_ data: Data, to path: String) throws {
        let tmpPath = "\(path).tmp.\(ProcessInfo.processInfo.processIdentifier)"
        let fd = open(tmpPath, O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        var writeErr: Error?
        data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            var remaining = rawBuf.count
            var offset = 0
            while remaining > 0 {
                let n = Darwin.write(fd, base.advanced(by: offset), remaining)
                if n < 0 {
                    if errno == EINTR { continue }
                    writeErr = POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                    return
                }
                remaining -= n
                offset += n
            }
        }
        _ = Darwin.fchmod(fd, 0o600)
        _ = Darwin.close(fd)
        if let err = writeErr {
            _ = Darwin.unlink(tmpPath)
            throw err
        }
        if Darwin.rename(tmpPath, path) != 0 {
            let code = errno
            _ = Darwin.unlink(tmpPath)
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
    }

    // MARK: - CLI Entrypoint (invoked by skrepa-ctl without Python)

    static func runCLI(arguments: [String]) -> Int32 {
        var dataDir = AppPaths.dataDir
        var directDns: String? = nil
        var singbox = AppPaths.resolvedSingboxBinary
        var outClient: String? = nil
        var outTest: String? = nil
        var cacheDb: String? = nil
        var mode = "build"

        var i = 1
        while i < arguments.count {
            switch arguments[i] {
            case "--build-config":
                mode = "build"
            case "--list-profiles":
                mode = "list-profiles"
            case "--data-dir":
                if i + 1 < arguments.count { dataDir = arguments[i + 1]; i += 1 }
            case "--direct-dns":
                if i + 1 < arguments.count { directDns = arguments[i + 1]; i += 1 }
            case "--singbox":
                if i + 1 < arguments.count { singbox = arguments[i + 1]; i += 1 }
            case "--out-client":
                if i + 1 < arguments.count { outClient = arguments[i + 1]; i += 1 }
            case "--out-test":
                if i + 1 < arguments.count { outTest = arguments[i + 1]; i += 1 }
            case "--cache-db":
                if i + 1 < arguments.count { cacheDb = arguments[i + 1]; i += 1 }
            default:
                break
            }
            i += 1
        }

        if mode == "list-profiles" {
            let pPath = "\(dataDir)/secrets/profiles.json"
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: pPath)),
                  let pf = try? JSONDecoder().decode(ProfilesFile.self, from: data) else {
                return 0
            }
            for (idx, p) in pf.profiles.filter(\.enabled).prefix(6).enumerated() {
                print("\(idx)|\(p.name) (\(p.protocolType))")
            }
            return 0
        }

        do {
            if outClient == nil && outTest == nil {
                bootstrapDataDirectory(at: dataDir)
            }
            let res = try buildConfigs(
                dataDir: dataDir,
                directDnsIP: directDns,
                singboxPath: singbox,
                outClientOverride: outClient,
                outTestOverride: outTest,
                cacheDbOverride: cacheDb
            )
            print("OK: sing-box configs validated (\(res.profilesCount) profiles, \(res.ruleSetsCount) rule_sets)")
            return 0
        } catch {
            fputs("ERROR: \(error.localizedDescription)\n", stderr)
            return 1
        }
    }
}
