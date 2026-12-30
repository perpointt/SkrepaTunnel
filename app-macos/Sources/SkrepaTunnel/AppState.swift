import AppKit
import Foundation
import SwiftUI

struct ShellResult {
    let exitCode: Int32
    let stdout: String
    let stderr: String
}

enum SidebarTab: String, CaseIterable, Identifiable {
    case dashboard = "Подключение"
    case rules = "Правила и сайты"
    case connections = "Соединения"
    case servers = "Серверы"
    case help = "Справка"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .dashboard: return "shield.lefthalf.filled"
        case .rules: return "list.bullet.rectangle"
        case .connections: return "network"
        case .servers: return "server.rack"
        case .help: return "questionmark.circle"
        }
    }
}

struct ToastBanner: Equatable {
    let text: String
    let isError: Bool
}

@MainActor
final class AppState: ObservableObject {
    @Published var selectedTab: SidebarTab = .dashboard

    // Live system status
    @Published var helperInstalled: Bool = false
    @Published var status: CtlStatus = CtlStatus()
    @Published var activeOutboundTag: String = ""
    @Published var availableOutbounds: [String] = []
    @Published var downloadTotal: Int64 = 0
    @Published var uploadTotal: Int64 = 0

    // Live Connections
    @Published var connections: [ClashConnection] = []
    @Published var connectionsPaused: Bool = false

    // Rules & Profiles
    @Published var rules: VpnRulesConfig = VpnRulesConfig()
    @Published var rulesDirty: Bool = false
    @Published var profilesFile: ProfilesFile = ProfilesFile(defaultProfileId: "", profiles: [])

    // IP check
    @Published var ipResult: IpCheckResult?
    @Published var checkingIP: Bool = false

    // Diagnostics & Logs
    @Published var logsText: String = ""
    @Published var transportTestOutput: String = ""
    @Published var runningTransportTest: Bool = false
    @Published var updatingRuleSets: Bool = false

    // UI state
    @Published var isBusy: Bool = false
    @Published var busyMessage: String = ""
    @Published var toast: ToastBanner?

    private var clashSecret: String = ""
    private var pollTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var cachedHelperMtime: Date?

    init() {
        ConfigBuilder.bootstrapDataDirectory()
        reloadLocalFiles()
        checkHelperInstalled()
        startPolling()
    }

    deinit {
        pollTask?.cancel()
        toastTask?.cancel()
    }

    // MARK: - Setup & File I/O

    func checkHelperInstalled() {
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: AppPaths.helperPath),
              fm.isExecutableFile(atPath: AppPaths.installedSingboxPath),
              fm.isExecutableFile(atPath: AppPaths.installedBuilderPath) else {
            helperInstalled = false
            cachedHelperMtime = nil
            return
        }
        let attrs = try? fm.attributesOfItem(atPath: AppPaths.helperPath)
        let mtime = attrs?[.modificationDate] as? Date
        if let mtime, mtime == cachedHelperMtime, helperInstalled {
            return
        }
        guard let content = try? String(contentsOfFile: AppPaths.helperPath, encoding: .utf8),
              content.contains("SKREPA_HELPER_VERSION=\(AppPaths.requiredHelperVersion)") else {
            helperInstalled = false
            cachedHelperMtime = nil
            return
        }
        cachedHelperMtime = mtime
        helperInstalled = true
    }

    func installSystemHelperViaGUI() async {
        guard !isBusy else { return }
        guard let scriptPath = AppPaths.bundledInstallScript,
              FileManager.default.fileExists(atPath: scriptPath) else {
            showToast("Скрипт установки не найден внутри приложения", isError: true)
            return
        }

        isBusy = true
        busyMessage = "Настраиваем системный компонент…"
        defer { isBusy = false; busyMessage = "" }

        let user = NSUserName()
        let cmd = "/bin/bash '\(escapeSingleQuotes(scriptPath))' --app-bundle '\(escapeSingleQuotes(AppPaths.appBundlePath))' --data-dir '\(escapeSingleQuotes(AppPaths.dataDir))' --user '\(escapeSingleQuotes(user))'"
        let appleScript = "do shell script \"\(escapeAppleScript(cmd))\" with administrator privileges"

        let res = await runProcess(executable: "/usr/bin/osascript", arguments: ["-e", appleScript])
        checkHelperInstalled()
        await refreshStatus()

        if res.exitCode == 0 && helperInstalled {
            showToast("Система настроена! Можно добавлять сервер и включать VPN.", isError: false)
        } else if res.stderr.contains("-128") || res.stderr.lowercased().contains("canceled") {
            showToast("Установка отменена", isError: true)
        } else {
            showToast("Ошибка настройки: \(extractError(res))", isError: true)
        }
    }

    private func escapeSingleQuotes(_ s: String) -> String {
        s.replacingOccurrences(of: "'", with: "'\\''")
    }

    private func escapeAppleScript(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    func reloadLocalFiles() {
        loadClashSecret()
        loadRules()
        loadProfiles()
    }

    private func loadClashSecret() {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: AppPaths.secretsPath)),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let secret = obj["clash_secret"] as? String else {
            return
        }
        clashSecret = secret
    }

    func loadRules() {
        do {
            let data = try Data(contentsOf: URL(fileURLWithPath: AppPaths.rulesPath))
            var loaded = try JSONDecoder().decode(VpnRulesConfig.self, from: data)
            let migrated = migrateStrayIPs(in: &loaded)
            rules = loaded
            if migrated {
                try? writeRulesToDisk()
            }
            rulesDirty = false
        } catch {
            showToast("Не удалось прочитать vpn-rules.json: \(error.localizedDescription)", isError: true)
        }
    }

    /// Moves any bare IP/CIDR entries that were previously added into domain lists
    /// over to `vpnIpCidrs` / `directIpCidrs`.
    private func migrateStrayIPs(in cfg: inout VpnRulesConfig) -> Bool {
        var changed = false

        var keptVpnSuffixes: [String] = []
        for entry in cfg.vpnDomainSuffixes {
            if let cidr = Formatters.normalizeIPOrCIDR(entry) {
                if !cfg.vpnIpCidrs.contains(cidr) {
                    cfg.vpnIpCidrs.insert(cidr, at: 0)
                }
                changed = true
            } else {
                keptVpnSuffixes.append(entry)
            }
        }
        if keptVpnSuffixes.count != cfg.vpnDomainSuffixes.count {
            cfg.vpnDomainSuffixes = keptVpnSuffixes
        }

        var keptVpnDomains: [String] = []
        for entry in cfg.vpnDomains {
            if let cidr = Formatters.normalizeIPOrCIDR(entry) {
                if !cfg.vpnIpCidrs.contains(cidr) {
                    cfg.vpnIpCidrs.insert(cidr, at: 0)
                }
                changed = true
            } else {
                keptVpnDomains.append(entry)
            }
        }
        if keptVpnDomains.count != cfg.vpnDomains.count {
            cfg.vpnDomains = keptVpnDomains
        }

        var keptDirectSuffixes: [String] = []
        for entry in cfg.directDomainSuffixes {
            if let cidr = Formatters.normalizeIPOrCIDR(entry) {
                if !cfg.directIpCidrs.contains(cidr) {
                    cfg.directIpCidrs.insert(cidr, at: 0)
                }
                changed = true
            } else {
                keptDirectSuffixes.append(entry)
            }
        }
        if keptDirectSuffixes.count != cfg.directDomainSuffixes.count {
            cfg.directDomainSuffixes = keptDirectSuffixes
        }

        return changed
    }

    func loadProfiles() {
        do {
            let data = try Data(contentsOf: URL(fileURLWithPath: AppPaths.profilesPath))
            profilesFile = try JSONDecoder().decode(ProfilesFile.self, from: data)
        } catch {
            showToast("Не удалось прочитать secrets/profiles.json: \(error.localizedDescription)", isError: true)
        }
    }

    func writeRulesToDisk() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        var data = try encoder.encode(rules)
        data.append(0x0A)
        try data.write(to: URL(fileURLWithPath: AppPaths.rulesPath), options: .atomic)
        rulesDirty = false
    }

    func writeProfilesToDisk() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        var data = try encoder.encode(profilesFile)
        data.append(0x0A)
        try ConfigBuilder.writeSecretData(data, to: AppPaths.profilesPath)
    }

    // MARK: - Polling

    func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refreshStatus()
                if self.status.clashApiUp {
                    await self.refreshClashProxies()
                    if !self.connectionsPaused && self.selectedTab == .connections {
                        await self.refreshClashConnections()
                    }
                } else {
                    self.connections = []
                    self.activeOutboundTag = ""
                }
                try? await Task.sleep(nanoseconds: 2_500_000_000)
            }
        }
    }

    func refreshStatus() async {
        checkHelperInstalled()
        guard helperInstalled else { return }
        let res = await runProcess(executable: AppPaths.helperPath, arguments: ["status"])
        if res.exitCode == 0, let data = res.stdout.data(using: .utf8),
           let parsed = try? JSONDecoder().decode(CtlStatus.self, from: data) {
            self.status = parsed
        }
    }

    // MARK: - Privileged Actions (via skrepa-ctl)

    func runCtl(_ args: [String]) async -> ShellResult {
        checkHelperInstalled()
        guard helperInstalled else {
            return ShellResult(
                exitCode: 127,
                stdout: "",
                stderr: "Сначала нажми «Настроить систему» на главном экране."
            )
        }
        return await runProcess(executable: "/usr/bin/sudo", arguments: ["-n", AppPaths.helperPath] + args)
    }

    func toggleVPN() async {
        guard !isBusy else { return }
        let turningOn = !status.vpnRunning
        if turningOn && !profilesFile.profiles.contains(where: { $0.enabled }) {
            showToast("Сначала добавь хотя бы один сервер", isError: true)
            selectedTab = .servers
            return
        }
        isBusy = true
        busyMessage = turningOn ? "Запускаем SkrepaTunnel…" : "Останавливаем SkrepaTunnel…"
        defer { isBusy = false; busyMessage = "" }

        let res = await runCtl([turningOn ? "start" : "stop"])
        await refreshStatus()
        if res.exitCode == 0 {
            if turningOn {
                showToast("SkrepaTunnel подключён", isError: false)
                await refreshClashProxies()
                await checkExitIP()
            } else {
                let extra = status.killSwitchEnabled ? " (Kill Switch продолжает блокировать утечки)" : ""
                showToast("VPN остановлен\(extra)", isError: false)
            }
        } else {
            showToast(extractError(res), isError: true)
        }
    }

    func setKillSwitch(_ enable: Bool) async {
        guard !isBusy else { return }
        isBusy = true
        busyMessage = enable ? "Включаем PF Kill Switch…" : "Отключаем PF Kill Switch…"
        defer { isBusy = false; busyMessage = "" }

        let res = await runCtl([enable ? "killswitch-on" : "killswitch-off"])
        await refreshStatus()
        if res.exitCode == 0 {
            showToast(
                enable
                    ? "PF Kill Switch включён — прямой выход мимо VPN заблокирован"
                    : "PF Kill Switch отключён — обычный режим сети",
                isError: false
            )
        } else {
            showToast(extractError(res), isError: true)
        }
    }

    func emergencyReset() async {
        isBusy = true
        busyMessage = "Восстанавливаем сеть…"
        defer { isBusy = false; busyMessage = "" }

        let res = await runCtl(["emergency-off"])
        await refreshStatus()
        if res.exitCode == 0 {
            showToast("Сеть восстановлена: VPN и Kill Switch выключены, DNS сброшен", isError: false)
        } else {
            showToast(extractError(res), isError: true)
        }
    }

    func saveAndApplyRules() async {
        guard !isBusy else { return }
        isBusy = true
        busyMessage = "Проверяем и применяем правила…"
        defer { isBusy = false; busyMessage = "" }

        do {
            try writeRulesToDisk()
        } catch {
            showToast("Ошибка записи vpn-rules.json: \(error.localizedDescription)", isError: true)
            return
        }

        if helperInstalled && profilesFile.profiles.contains(where: { $0.enabled }) {
            let res = await runCtl(["reload"])
            await refreshStatus()
            if res.exitCode == 0 {
                showToast("Правила сохранены и применены", isError: false)
            } else {
                showToast("Ошибка применения правил: \(extractError(res))", isError: true)
            }
        } else if profilesFile.profiles.contains(where: { $0.enabled }) {
            do {
                _ = try ConfigBuilder.buildConfigs()
                showToast("Правила сохранены", isError: false)
            } catch {
                showToast("Ошибка проверки правил: \(error.localizedDescription)", isError: true)
            }
        } else {
            showToast("Правила сохранены", isError: false)
        }
    }

    func addDomainToVPN(_ rawTarget: String, applyImmediately: Bool = true) async {
        if let cidr = Formatters.normalizeIPOrCIDR(rawTarget) {
            if !rules.vpnIpCidrs.contains(cidr) {
                rules.vpnIpCidrs.insert(cidr, at: 0)
                rulesDirty = true
            }
            rules.directIpCidrs.removeAll { $0 == cidr }
            if applyImmediately {
                await saveAndApplyRules()
            }
            return
        }

        let domain = Formatters.normalizeDomain(rawTarget)
        guard !domain.isEmpty else { return }

        if !rules.vpnDomainSuffixes.contains(domain) {
            rules.vpnDomainSuffixes.insert(domain, at: 0)
            rulesDirty = true
        }
        // Remove from direct overrides if present
        rules.directDomainSuffixes.removeAll { $0 == domain }

        if applyImmediately {
            await saveAndApplyRules()
        }
    }

    func saveAndApplyProfiles(resetCache: Bool = false) async {
        guard !isBusy else { return }
        isBusy = true
        busyMessage = "Сохраняем серверы и пересобираем конфиг…"
        defer { isBusy = false; busyMessage = "" }

        // Ensure at least one profile is enabled when list is non-empty; reload from disk on rejection so UI stays in sync
        if !profilesFile.profiles.isEmpty && !profilesFile.profiles.contains(where: { $0.enabled }) {
            loadProfiles()
            showToast("Нужен хотя бы один включённый сервер", isError: true)
            return
        }
        if !profilesFile.profiles.contains(where: { $0.id == profilesFile.defaultProfileId && $0.enabled }) {
            if let first = profilesFile.profiles.first(where: { $0.enabled }) {
                profilesFile.defaultProfileId = first.id
            }
        }

        do {
            try writeProfilesToDisk()
        } catch {
            showToast("Ошибка записи profiles.json: \(error.localizedDescription)", isError: true)
            return
        }

        if helperInstalled {
            let args = resetCache ? ["reload", "--reset-cache"] : ["reload"]
            let res = await runCtl(args)
            await refreshStatus()
            await refreshClashProxies()
            if res.exitCode == 0 {
                showToast("Список серверов сохранён и применён", isError: false)
            } else {
                showToast("Ошибка конфига: \(extractError(res))", isError: true)
            }
        } else {
            do {
                _ = try ConfigBuilder.buildConfigs()
                showToast("Сервер сохранён", isError: false)
            } catch {
                showToast("Ошибка проверки: \(error.localizedDescription)", isError: true)
            }
        }
    }

    func updateRuleSets() async {
        guard !updatingRuleSets else { return }
        updatingRuleSets = true
        defer { updatingRuleSets = false }

        let res: ShellResult
        if helperInstalled {
            res = await runCtl(["update-rules"])
        } else if let script = AppPaths.bundledUpdateScript {
            res = await runProcess(executable: "/bin/bash", arguments: [script, AppPaths.rulesetsDir])
        } else {
            showToast("Скрипт обновления не найден", isError: true)
            return
        }

        if res.exitCode == 0 {
            showToast("Списки обновлены", isError: false)
        } else {
            showToast("Ошибка обновления: \(extractError(res))", isError: true)
        }
    }

    func refreshLogs() async {
        if helperInstalled {
            let res = await runCtl(["logs", "180"])
            logsText = res.stdout.isEmpty ? res.stderr : res.stdout
        } else {
            logsText = "Логи появятся после первичной настройки и запуска VPN."
        }
    }

    func runTransportTest() async {
        guard !runningTransportTest else { return }
        guard profilesFile.profiles.contains(where: { $0.enabled }) else {
            showToast("Сначала добавь сервер во вкладке «Серверы»", isError: true)
            return
        }
        runningTransportTest = true
        transportTestOutput = "Проверяем включённые серверы (20–40 секунд)…\n"
        defer { runningTransportTest = false }

        let res: ShellResult
        if helperInstalled {
            res = await runCtl(["test-transports"])
        } else if let script = AppPaths.bundledTestScript {
            res = await runProcess(executable: "/bin/bash", arguments: [script])
        } else {
            transportTestOutput = "Скрипт проверки не найден."
            return
        }
        let combined = [res.stdout, res.stderr].filter { !$0.isEmpty }.joined(separator: "\n")
        transportTestOutput = combined.isEmpty ? "Нет вывода" : combined
    }

    // MARK: - Clash API

    func refreshClashProxies() async {
        guard let url = URL(string: "\(AppPaths.clashBaseURL)/proxies/proxy-select") else { return }
        var req = URLRequest(url: url)
        req.timeoutInterval = 2
        if !clashSecret.isEmpty {
            req.setValue("Bearer \(clashSecret)", forHTTPHeaderField: "Authorization")
        }
        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            let group = try JSONDecoder().decode(ClashProxyGroup.self, from: data)
            self.activeOutboundTag = group.now ?? ""
            self.availableOutbounds = (group.all ?? []).filter { $0 != "direct" }
        } catch {
            // Silently ignore transient API errors while restarting
        }
    }

    func selectOutbound(_ tag: String) async {
        guard let url = URL(string: "\(AppPaths.clashBaseURL)/proxies/proxy-select") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "PUT"
        req.timeoutInterval = 3
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !clashSecret.isEmpty {
            req.setValue("Bearer \(clashSecret)", forHTTPHeaderField: "Authorization")
        }
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["name": tag])
        do {
            let (_, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                self.activeOutboundTag = tag
                showToast("Активный канал переключён на: \(profileDisplayName(for: tag))", isError: false)
                await checkExitIP()
            }
        } catch {
            showToast("Не удалось переключить канал: \(error.localizedDescription)", isError: true)
        }
    }

    func refreshClashConnections() async {
        guard let url = URL(string: "\(AppPaths.clashBaseURL)/connections") else { return }
        var req = URLRequest(url: url)
        req.timeoutInterval = 2
        if !clashSecret.isEmpty {
            req.setValue("Bearer \(clashSecret)", forHTTPHeaderField: "Authorization")
        }
        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            let decoded = try JSONDecoder().decode(ClashConnectionsResponse.self, from: data)
            self.downloadTotal = decoded.downloadTotal ?? 0
            self.uploadTotal = decoded.uploadTotal ?? 0
            let list = decoded.connections ?? []
            self.connections = list.sorted { $0.start > $1.start }
        } catch {
            // Ignore transient polling error
        }
    }

    // MARK: - Exit IP Check

    func checkExitIP() async {
        guard !checkingIP else { return }
        checkingIP = true
        defer { checkingIP = false }

        let ipRes = await runProcess(
            executable: "/usr/bin/curl",
            arguments: ["-fsSL", "--max-time", "8", "https://api.ipify.org"]
        )
        let ip = ipRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ipRes.exitCode == 0, Formatters.isValidIP(ip) else {
            self.ipResult = nil
            if status.killSwitchEnabled && !status.vpnRunning {
                showToast("Запрос заблокирован PF Kill Switch — утечки IP нет!", isError: false)
            } else {
                showToast("Не удалось определить внешний IP (таймаут)", isError: true)
            }
            return
        }

        // ip-api.com is in vpn_domain_suffixes so lookup rides over the VPN tunnel when VPN is ON;
        // falls back to HTTPS ipinfo.io if ip-api.com is unreachable.
        let metaRes = await runProcess(
            executable: "/usr/bin/curl",
            arguments: [
                "-fsSL", "--max-time", "8",
                "http://ip-api.com/json/\(ip)?fields=status,country,city,isp,org,as,proxy,hosting"
            ]
        )

        var country = "—"
        var city = ""
        var isp = "—"
        var asn = ""
        var isHosting = false
        var isProxy = false

        if metaRes.exitCode == 0,
           let data = metaRes.stdout.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           (obj["status"] as? String) == "success" {
            country = (obj["country"] as? String) ?? "—"
            city = (obj["city"] as? String) ?? ""
            isp = (obj["isp"] as? String) ?? (obj["org"] as? String) ?? "—"
            asn = (obj["as"] as? String) ?? ""
            isHosting = (obj["hosting"] as? Bool) ?? false
            isProxy = (obj["proxy"] as? Bool) ?? false
        } else {
            let fallbackRes = await runProcess(
                executable: "/usr/bin/curl",
                arguments: ["-fsSL", "--max-time", "8", "https://ipinfo.io/\(ip)/json"]
            )
            if fallbackRes.exitCode == 0,
               let data = fallbackRes.stdout.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                country = (obj["country"] as? String) ?? "—"
                city = (obj["city"] as? String) ?? ""
                let org = (obj["org"] as? String) ?? "—"
                isp = org
                asn = org
            }
        }

        self.ipResult = IpCheckResult(
            ip: ip,
            country: country,
            city: city,
            isp: isp,
            asn: asn,
            isHosting: isHosting,
            isProxy: isProxy,
            checkedAt: Date()
        )
    }

    // MARK: - Helpers

    func profileDisplayName(for tag: String) -> String {
        if tag == "proxy-auto" { return "Автовыбор (по пингу)" }
        if let p = profilesFile.profiles.first(where: { $0.id == tag }) {
            return p.name
        }
        return tag.isEmpty ? "—" : tag
    }

    func showToast(_ text: String, isError: Bool) {
        toastTask?.cancel()
        toast = ToastBanner(text: text, isError: isError)
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            if !Task.isCancelled {
                await MainActor.run { self.toast = nil }
            }
        }
    }

    private func extractError(_ res: ShellResult) -> String {
        let msg = res.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        if !msg.isEmpty {
            return String(msg.suffix(240))
        }
        let out = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return out.isEmpty ? "Код ошибки \(res.exitCode)" : String(out.suffix(240))
    }

    nonisolated func runProcess(executable: String, arguments: [String]) async -> ShellResult {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: executable)
                proc.arguments = arguments
                let outPipe = Pipe()
                let errPipe = Pipe()
                proc.standardOutput = outPipe
                proc.standardError = errPipe
                do {
                    try proc.run()
                    // Drain stdout and stderr concurrently BEFORE waitUntilExit to prevent 64KB pipe deadlock
                    var outData = Data()
                    var errData = Data()
                    let group = DispatchGroup()
                    group.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                        group.leave()
                    }
                    group.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                        group.leave()
                    }
                    group.wait()
                    proc.waitUntilExit()
                    cont.resume(returning: ShellResult(
                        exitCode: proc.terminationStatus,
                        stdout: String(data: outData, encoding: .utf8) ?? "",
                        stderr: String(data: errData, encoding: .utf8) ?? ""
                    ))
                } catch {
                    cont.resume(returning: ShellResult(exitCode: -1, stdout: "", stderr: error.localizedDescription))
                }
            }
        }
    }
}
