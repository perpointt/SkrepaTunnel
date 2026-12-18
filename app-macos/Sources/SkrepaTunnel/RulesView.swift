import AppKit
import SwiftUI

enum RulesSubTab: String, CaseIterable, Identifiable {
    case domains = "Сайты и IP"
    case apps = "Приложения"
    case direct = "Исключения"
    case ruleSets = "Готовые списки"

    var id: String { rawValue }
}

struct RulesView: View {
    @EnvironmentObject var state: AppState
    @State private var subTab: RulesSubTab = .domains
    @State private var searchText: String = ""
    @State private var newDomain: String = ""
    @State private var newKeyword: String = ""
    @State private var newDirectDomain: String = ""
    @State private var newAppName: String = ""

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Через VPN идут только сайты, IP-адреса, приложения и списки ниже — остальное работает напрямую. Поддомены и их IP подхватываются автоматически.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Picker("", selection: $subTab) {
                    ForEach(RulesSubTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 10)

            Divider()

            Group {
                switch subTab {
                case .domains: domainsSection
                case .apps: appsSection
                case .direct: directSection
                case .ruleSets: ruleSetsSection
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            Divider()

            HStack {
                if state.rulesDirty {
                    Label("Есть несохранённые изменения", systemImage: "circle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else {
                    Text("Изменений нет")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if state.rulesDirty {
                    Button("Отменить") {
                        state.loadRules()
                    }
                }

                Button {
                    Task { await state.saveAndApplyRules() }
                } label: {
                    Label("Сохранить и применить", systemImage: "checkmark.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(state.isBusy)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .navigationTitle("Правила и сайты")
    }

    // MARK: - 1. Domains

    private var domainsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                TextField("Домен, ссылка или IP / подсеть (например, example.com или 38.7.145.241)", text: $newDomain)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { addVpnDomain() }
                Button("Добавить в VPN") { addVpnDomain() }
                    .buttonStyle(.borderedProminent)
                    .disabled(newDomain.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Поиск по сайтам и IP…", text: $searchText)
                    .textFieldStyle(.plain)
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                Text("Сайтов: \(state.rules.vpnDomainSuffixes.count + state.rules.vpnDomains.count) · IP: \(state.rules.vpnIpCidrs.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(7)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 8))

            List {
                let filteredCidrs = state.rules.vpnIpCidrs.filter {
                    searchText.isEmpty || $0.localizedCaseInsensitiveContains(searchText)
                }
                if !filteredCidrs.isEmpty {
                    Section("IP-адреса и подсети через VPN") {
                        ForEach(filteredCidrs, id: \.self) { cidr in
                            HStack {
                                Image(systemName: "network")
                                    .foregroundStyle(.orange)
                                Text(cidr)
                                    .font(.system(.body, design: .monospaced))
                                if cidr.hasSuffix("/32") || cidr.hasSuffix("/128") {
                                    Text("точный IP")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                } else {
                                    Text("подсеть")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button(role: .destructive) {
                                    state.rules.vpnIpCidrs.removeAll { $0 == cidr }
                                    state.rulesDirty = true
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                }

                Section("Сайты через VPN") {
                    let filtered = state.rules.vpnDomainSuffixes.filter {
                        searchText.isEmpty || $0.localizedCaseInsensitiveContains(searchText)
                    }
                    ForEach(filtered, id: \.self) { dom in
                        HStack {
                            Image(systemName: "globe")
                                .foregroundStyle(.blue)
                            Text(dom)
                                .font(.system(.body, design: .monospaced))
                            Text("и поддомены")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button(role: .destructive) {
                                state.rules.vpnDomainSuffixes.removeAll { $0 == dom }
                                state.rulesDirty = true
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }

                if !state.rules.vpnDomains.isEmpty {
                    Section("Только точный домен") {
                        ForEach(state.rules.vpnDomains, id: \.self) { dom in
                            HStack {
                                Image(systemName: "target")
                                    .foregroundStyle(.purple)
                                Text(dom)
                                    .font(.system(.body, design: .monospaced))
                                Spacer()
                                Button(role: .destructive) {
                                    state.rules.vpnDomains.removeAll { $0 == dom }
                                    state.rulesDirty = true
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                }

                Section("По слову в адресе (например, speedtest)") {
                    HStack {
                        TextField("Слово в домене…", text: $newKeyword)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { addKeyword() }
                        Button("Добавить") { addKeyword() }
                            .disabled(newKeyword.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    ForEach(state.rules.vpnDomainKeywords, id: \.self) { kw in
                        HStack {
                            Image(systemName: "text.magnifyingglass")
                                .foregroundStyle(.teal)
                            Text("*\(kw)*")
                                .font(.system(.body, design: .monospaced))
                            Spacer()
                            Button(role: .destructive) {
                                state.rules.vpnDomainKeywords.removeAll { $0 == kw }
                                state.rulesDirty = true
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
            }
            .listStyle(.inset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(16)
    }

    // MARK: - 2. Applications

    private var appsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Весь трафик этих программ идёт через VPN.")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Button {
                    pickMacApplication()
                } label: {
                    Label("Выбрать приложение…", systemImage: "app.badge.plus")
                }
                .buttonStyle(.borderedProminent)

                TextField("Или имя процесса (например, Cursor)", text: $newAppName)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { addAppName() }

                Button("Добавить") { addAppName() }
                    .disabled(newAppName.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            List {
                ForEach(state.rules.vpnProcessNames, id: \.self) { proc in
                    HStack {
                        Image(systemName: "app.fill")
                            .foregroundStyle(.indigo)
                        Text(proc)
                            .font(.system(.body, design: .monospaced))
                        Spacer()
                        Button(role: .destructive) {
                            state.rules.vpnProcessNames.removeAll { $0 == proc }
                            state.rulesDirty = true
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
            .listStyle(.inset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(16)
    }

    // MARK: - 3. Direct Overrides

    private var directSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Эти сайты и IP-адреса всегда идут напрямую, даже если попали в готовые списки VPN.")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                TextField("Домен или IP (например, sberbank.ru или 1.2.3.4)", text: $newDirectDomain)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { addDirectDomain() }
                Button("Добавить") { addDirectDomain() }
                    .buttonStyle(.borderedProminent)
                    .disabled(newDirectDomain.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            if state.rules.directDomainSuffixes.isEmpty && state.rules.directIpCidrs.isEmpty {
                ContentUnavailableView(
                    "Исключений нет",
                    systemImage: "arrow.uturn.right.circle",
                    description: Text("Всё вне VPN-списка уже идёт напрямую. Сюда добавляй только то, что нужно принудительно пустить мимо VPN.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    if !state.rules.directIpCidrs.isEmpty {
                        Section("IP-адреса и подсети напрямую") {
                            ForEach(state.rules.directIpCidrs, id: \.self) { cidr in
                                HStack {
                                    Image(systemName: "network")
                                        .foregroundStyle(.green)
                                    Text(cidr)
                                        .font(.system(.body, design: .monospaced))
                                    Spacer()
                                    Button(role: .destructive) {
                                        state.rules.directIpCidrs.removeAll { $0 == cidr }
                                        state.rulesDirty = true
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(.borderless)
                                }
                            }
                        }
                    }

                    if !state.rules.directDomainSuffixes.isEmpty {
                        Section("Сайты напрямую") {
                            ForEach(state.rules.directDomainSuffixes, id: \.self) { dom in
                                HStack {
                                    Image(systemName: "arrow.uturn.right")
                                        .foregroundStyle(.green)
                                    Text(dom)
                                        .font(.system(.body, design: .monospaced))
                                    Spacer()
                                    Button(role: .destructive) {
                                        state.rules.directDomainSuffixes.removeAll { $0 == dom }
                                        state.rulesDirty = true
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(.borderless)
                                }
                            }
                        }
                    }
                }
                .listStyle(.inset)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(16)
    }

    // MARK: - 4. Rule-Sets

    private var ruleSetsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Готовые наборы доменов и IP для популярных сервисов и заблокированных сайтов.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    Task { await state.updateRuleSets() }
                } label: {
                    if state.updatingRuleSets {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Обновить списки", systemImage: "arrow.down.circle")
                    }
                }
                .disabled(state.updatingRuleSets)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)

            List {
                ForEach(RuleSetCatalog.categories, id: \.self) { cat in
                    Section(cat) {
                        ForEach(RuleSetCatalog.all.filter { $0.category == cat }) { item in
                            Toggle(isOn: Binding(
                                get: { state.rules.enabledRuleSets.contains(item.id) },
                                set: { enabled in
                                    if enabled {
                                        if !state.rules.enabledRuleSets.contains(item.id) {
                                            state.rules.enabledRuleSets.append(item.id)
                                        }
                                    } else {
                                        state.rules.enabledRuleSets.removeAll { $0 == item.id }
                                    }
                                    state.rulesDirty = true
                                }
                            )) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.callout.weight(.medium))
                                    Text(item.description)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .toggleStyle(.switch)
                        }
                    }
                }
            }
            .listStyle(.inset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Helpers

    private func addVpnDomain() {
        if let cidr = Formatters.normalizeIPOrCIDR(newDomain) {
            if !state.rules.vpnIpCidrs.contains(cidr) {
                state.rules.vpnIpCidrs.insert(cidr, at: 0)
                state.rules.directIpCidrs.removeAll { $0 == cidr }
                state.rulesDirty = true
                state.showToast("Добавлен IP \(cidr). Нажми «Сохранить и применить».", isError: false)
            }
            newDomain = ""
            return
        }

        let dom = Formatters.normalizeDomain(newDomain)
        guard !dom.isEmpty else { return }
        if !state.rules.vpnDomainSuffixes.contains(dom) {
            state.rules.vpnDomainSuffixes.insert(dom, at: 0)
            state.rules.directDomainSuffixes.removeAll { $0 == dom }
            state.rulesDirty = true
        }
        newDomain = ""
    }

    private func addKeyword() {
        let kw = newKeyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !kw.isEmpty else { return }
        if !state.rules.vpnDomainKeywords.contains(kw) {
            state.rules.vpnDomainKeywords.append(kw)
            state.rulesDirty = true
        }
        newKeyword = ""
    }

    private func addDirectDomain() {
        if let cidr = Formatters.normalizeIPOrCIDR(newDirectDomain) {
            if !state.rules.directIpCidrs.contains(cidr) {
                state.rules.directIpCidrs.insert(cidr, at: 0)
                state.rulesDirty = true
            }
            newDirectDomain = ""
            return
        }

        let dom = Formatters.normalizeDomain(newDirectDomain)
        guard !dom.isEmpty else { return }
        if !state.rules.directDomainSuffixes.contains(dom) {
            state.rules.directDomainSuffixes.insert(dom, at: 0)
            state.rulesDirty = true
        }
        newDirectDomain = ""
    }

    private func addAppName() {
        let name = newAppName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if !state.rules.vpnProcessNames.contains(name) {
            state.rules.vpnProcessNames.append(name)
            state.rulesDirty = true
        }
        newAppName = ""
    }

    private func pickMacApplication() {
        let panel = NSOpenPanel()
        panel.title = "Выбери приложение"
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        if panel.runModal() == .OK, let url = panel.url {
            let bundle = Bundle(url: url)
            let execName = (bundle?.infoDictionary?["CFBundleExecutable"] as? String)
                ?? url.deletingPathExtension().lastPathComponent
            if !execName.isEmpty, !state.rules.vpnProcessNames.contains(execName) {
                state.rules.vpnProcessNames.append(execName)
                state.rulesDirty = true
                state.showToast("Добавлено: \(execName). Нажми «Сохранить и применить».", isError: false)
            }
        }
    }
}
