import SwiftUI

struct ServersView: View {
    @EnvironmentObject var state: AppState
    @State private var editingProfile: ServerProfile?
    @State private var isCreatingNew: Bool = false
    @State private var showingURIImport: Bool = false
    @State private var uriInput: String = ""
    @State private var uriError: String = ""

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Твои подключения. Можно выбрать основное, добавить новый сервер вручную или вставить готовую ссылку.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack {
                    Button {
                        isCreatingNew = true
                        editingProfile = ServerProfile.empty(protocolType: .hysteria2)
                    } label: {
                        Label("Добавить сервер", systemImage: "plus.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        uriInput = ""
                        uriError = ""
                        showingURIImport = true
                    } label: {
                        Label("Импорт по ссылке", systemImage: "link.badge.plus")
                    }

                    Spacer()

                    Text("Всего: \(state.profilesFile.profiles.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 10)

            Divider()

            if state.profilesFile.profiles.isEmpty {
                ContentUnavailableView(
                    "Нет серверов",
                    systemImage: "server.rack",
                    description: Text("Нажми «Добавить сервер» или «Импорт по ссылке», чтобы добавить первое подключение.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(state.profilesFile.profiles) { profile in
                        serverCard(profile)
                    }
                }
                .listStyle(.inset)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .navigationTitle("Серверы")
        .sheet(item: $editingProfile) { profile in
            ServerEditorSheet(
                initialProfile: profile,
                isNew: isCreatingNew,
                existingIds: Set(state.profilesFile.profiles.map(\.id)),
                onSave: { updated in
                    if isCreatingNew {
                        state.profilesFile.profiles.append(updated)
                        if state.profilesFile.profiles.count == 1 {
                            state.profilesFile.defaultProfileId = updated.id
                        }
                    } else if let idx = state.profilesFile.profiles.firstIndex(where: { $0.id == updated.id }) {
                        state.profilesFile.profiles[idx] = updated
                    }
                    editingProfile = nil
                    Task { await state.saveAndApplyProfiles(resetCache: false) }
                },
                onCancel: {
                    editingProfile = nil
                }
            )
        }
        .sheet(isPresented: $showingURIImport) {
            uriImportSheet
        }
    }

    private func serverCard(_ profile: ServerProfile) -> some View {
        let isDefault = state.profilesFile.defaultProfileId == profile.id
        let isActiveNow = state.status.vpnRunning && state.activeOutboundTag == profile.id

        return HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(profile.name)
                        .font(.headline)

                    Text(profile.parsedProtocol.shortBadge)
                        .font(.caption2.bold())
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.15))
                        .foregroundStyle(Color.accentColor)
                        .clipShape(Capsule())

                    if isDefault {
                        Label("Основной", systemImage: "star.fill")
                            .font(.caption2.bold())
                            .foregroundStyle(.orange)
                    }

                    if isActiveNow {
                        Label("Активен", systemImage: "bolt.fill")
                            .font(.caption2.bold())
                            .foregroundStyle(.green)
                    }
                }

                HStack(spacing: 14) {
                    Label(endpointSummary(profile), systemImage: "network")
                    if !profile.sni.isEmpty {
                        Label("SNI: \(profile.sni)", systemImage: "lock")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                if !profile.notes.isEmpty {
                    Text(profile.notes)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Toggle("", isOn: Binding(
                get: { profile.enabled },
                set: { newVal in
                    if !newVal {
                        let enabledCount = state.profilesFile.profiles.filter(\.enabled).count
                        if enabledCount <= 1 && profile.enabled {
                            state.showToast("Нужен хотя бы один включённый сервер", isError: true)
                            return
                        }
                    }
                    if let idx = state.profilesFile.profiles.firstIndex(where: { $0.id == profile.id }) {
                        state.profilesFile.profiles[idx].enabled = newVal
                        Task { await state.saveAndApplyProfiles(resetCache: false) }
                    }
                }
            ))
            .labelsHidden()
            .toggleStyle(.switch)

            if !isDefault && profile.enabled {
                Button("Сделать основным") {
                    state.profilesFile.defaultProfileId = profile.id
                    Task { await state.saveAndApplyProfiles(resetCache: true) }
                }
                .controlSize(.small)
            }

            Button {
                isCreatingNew = false
                editingProfile = profile
            } label: {
                Image(systemName: "pencil")
            }
            .buttonStyle(.borderless)
            .help("Изменить")

            Button(role: .destructive) {
                guard state.profilesFile.profiles.count > 1 else {
                    state.showToast("Нельзя удалить единственный сервер", isError: true)
                    return
                }
                let remainingEnabled = state.profilesFile.profiles.filter { $0.id != profile.id && $0.enabled }
                guard !remainingEnabled.isEmpty else {
                    state.showToast("Сначала включи другой сервер перед удалением единственного активного", isError: true)
                    return
                }
                state.profilesFile.profiles.removeAll { $0.id == profile.id }
                Task { await state.saveAndApplyProfiles(resetCache: true) }
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help("Удалить")
        }
        .padding(.vertical, 5)
    }

    private func endpointSummary(_ p: ServerProfile) -> String {
        if !p.serverPorts.isEmpty {
            return "\(p.server):[\(p.serverPorts)] (\(p.hopInterval))"
        }
        return "\(p.server):\(p.serverPort)"
    }

    private var uriImportSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Импорт по ссылке")
                .font(.title3.bold())

            Text("Вставь ссылку вида hy2://, vless:// или anytls://.")
                .font(.caption)
                .foregroundStyle(.secondary)

            TextEditor(text: $uriInput)
                .font(.system(.callout, design: .monospaced))
                .frame(height: 90)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.15)))

            if !uriError.isEmpty {
                Text(uriError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Отмена") { showingURIImport = false }
                Button("Импортировать") {
                    do {
                        let parsed = try URIParser.parse(uriInput)
                        showingURIImport = false
                        isCreatingNew = true
                        editingProfile = parsed
                    } catch {
                        uriError = error.localizedDescription
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(uriInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}

// MARK: - Server Add / Edit Sheet

struct ServerEditorSheet: View {
    @State var profile: ServerProfile
    let isNew: Bool
    let existingIds: Set<String>
    let onSave: (ServerProfile) -> Void
    let onCancel: () -> Void
    @State private var validationError: String = ""

    init(
        initialProfile: ServerProfile,
        isNew: Bool,
        existingIds: Set<String> = [],
        onSave: @escaping (ServerProfile) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self._profile = State(initialValue: initialProfile)
        self.isNew = isNew
        self.existingIds = existingIds
        self.onSave = onSave
        self.onCancel = onCancel
    }

    var proto: ServerProtocol {
        ServerProtocol(rawValue: profile.protocolType) ?? .hysteria2
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(isNew ? "Новый сервер" : "Настройки сервера")
                    .font(.title3.bold())
                Spacer()
            }
            .padding(16)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    fieldBlock(title: "Название", help: "Как сервер будет называться в списке.") {
                        TextField("Например: Литва (Hysteria 2)", text: $profile.name)
                            .textFieldStyle(.roundedBorder)
                    }

                    fieldBlock(title: "Протокол", help: proto.description) {
                        Picker("Протокол", selection: $profile.protocolType) {
                            ForEach(ServerProtocol.allCases) { p in
                                Text(p.displayName).tag(p.rawValue)
                            }
                        }
                        .labelsHidden()
                    }

                    HStack(spacing: 12) {
                        fieldBlock(title: "Адрес (IP или домен)", help: "Адрес входного сервера.") {
                            TextField("example.com", text: $profile.server)
                                .textFieldStyle(.roundedBorder)
                        }

                        fieldBlock(title: "Порт", help: "Обычно 443.") {
                            TextField("443", value: $profile.serverPort, format: .number)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 90)
                        }
                    }

                    fieldBlock(title: "SNI", help: "Домен для TLS-сертификата или маскировки.") {
                        TextField("app.example.uk", text: $profile.sni)
                            .textFieldStyle(.roundedBorder)
                    }

                    switch proto {
                    case .hysteria2:
                        fieldBlock(title: "Пароль", help: "Пароль Hysteria 2.") {
                            SecureField("Пароль", text: $profile.password)
                                .textFieldStyle(.roundedBorder)
                        }

                        fieldBlock(title: "Salamander (необязательно)", help: "Пароль обфускации UDP-трафика.") {
                            SecureField("Пароль обфускации", text: $profile.obfsPassword)
                                .textFieldStyle(.roundedBorder)
                        }

                        HStack(spacing: 12) {
                            fieldBlock(title: "Диапазон портов", help: "Например, 20000:40000 (или пусто).") {
                                TextField("20000:40000", text: $profile.serverPorts)
                                    .textFieldStyle(.roundedBorder)
                            }
                            fieldBlock(title: "Интервал", help: "Частота смены порта.") {
                                TextField("30s", text: $profile.hopInterval)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 100)
                            }
                        }

                        HStack(spacing: 12) {
                            fieldBlock(title: "Отдача (Мбит/с)", help: "Обычно 50–100.") {
                                TextField("100", value: $profile.upMbps, format: .number)
                                    .textFieldStyle(.roundedBorder)
                            }
                            fieldBlock(title: "Загрузка (Мбит/с)", help: "Обычно 100.") {
                                TextField("100", value: $profile.downMbps, format: .number)
                                    .textFieldStyle(.roundedBorder)
                            }
                        }

                    case .anytls:
                        fieldBlock(title: "Пароль", help: "Пароль AnyTLS.") {
                            SecureField("Пароль", text: $profile.password)
                                .textFieldStyle(.roundedBorder)
                        }
                        fingerprintField

                    case .vlessHttpUpgrade:
                        fieldBlock(title: "UUID", help: "Идентификатор пользователя VLESS.") {
                            SecureField("xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx", text: $profile.uuid)
                                .textFieldStyle(.roundedBorder)
                        }
                        fieldBlock(title: "Путь (Path)", help: "URL-путь на сервере, например /ws.") {
                            TextField("/path", text: $profile.path)
                                .textFieldStyle(.roundedBorder)
                        }
                        fingerprintField

                    case .vlessReality:
                        fieldBlock(title: "UUID", help: "Идентификатор пользователя VLESS.") {
                            SecureField("xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx", text: $profile.uuid)
                                .textFieldStyle(.roundedBorder)
                        }
                        fieldBlock(title: "Public Key (pbk)", help: "Публичный ключ REALITY.") {
                            TextField("Public Key", text: $profile.realityPublicKey)
                                .textFieldStyle(.roundedBorder)
                        }
                        fieldBlock(title: "Short ID (sid)", help: "Короткий ID REALITY.") {
                            TextField("Short ID", text: $profile.realityShortId)
                                .textFieldStyle(.roundedBorder)
                        }
                        fingerprintField
                    }

                    fieldBlock(title: "Заметка", help: "Необязательно.") {
                        TextField("Краткое описание", text: $profile.notes)
                            .textFieldStyle(.roundedBorder)
                    }

                    if !validationError.isEmpty {
                        Text(validationError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                .padding(18)
            }

            Divider()

            HStack {
                Spacer()
                Button("Отмена", action: onCancel)
                Button("Сохранить") {
                    validateAndSave()
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(14)
        }
        .frame(width: 520, height: 590)
    }

    private var fingerprintField: some View {
        fieldBlock(title: "Отпечаток браузера", help: "Под какой браузер маскировать TLS.") {
            Picker("Fingerprint", selection: $profile.fingerprint) {
                Text("Chrome").tag("chrome")
                Text("Safari").tag("safari")
                Text("Firefox").tag("firefox")
                Text("Edge").tag("edge")
            }
            .labelsHidden()
            .frame(maxWidth: 180)
        }
    }

    private func fieldBlock<Content: View>(title: String, help: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.callout.weight(.medium))
            content()
            Text(help)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func validateAndSave() {
        profile.name = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
        profile.server = profile.server.trimmingCharacters(in: .whitespacesAndNewlines)
        profile.sni = profile.sni.trimmingCharacters(in: .whitespacesAndNewlines)
        profile.serverPorts = profile.serverPorts.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "-", with: ":")
        profile.hopInterval = profile.hopInterval.trimmingCharacters(in: .whitespacesAndNewlines)
        if profile.name.isEmpty {
            validationError = "Укажи название."
            return
        }
        if profile.server.isEmpty {
            validationError = "Укажи адрес сервера."
            return
        }
        if !(1...65535).contains(profile.serverPort) {
            validationError = "Порт должен быть от 1 до 65535."
            return
        }
        if profile.sni.isEmpty {
            profile.sni = profile.server
        }
        switch proto {
        case .hysteria2:
            if profile.password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                validationError = "Укажи пароль Hysteria 2."
                return
            }
            if !profile.serverPorts.isEmpty {
                let parts = profile.serverPorts.split(separator: ":")
                guard parts.count == 2,
                      let p1 = Int(parts[0]), let p2 = Int(parts[1]),
                      (1...65535).contains(p1), (1...65535).contains(p2), p1 <= p2 else {
                    validationError = "Диапазон портов должен быть вида 20000:40000."
                    return
                }
            }
            if !profile.hopInterval.isEmpty && profile.hopInterval.range(of: #"^\d+(ms|s|m|h)$"#, options: .regularExpression) == nil {
                validationError = "Интервал должен быть вида 30s или 1m."
                return
            }
            if profile.upMbps < 0 || profile.downMbps < 0 {
                validationError = "Скорость не может быть отрицательной."
                return
            }
        case .anytls:
            if profile.password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                validationError = "Укажи пароль AnyTLS."
                return
            }
        case .vlessHttpUpgrade:
            if profile.uuid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                validationError = "Укажи UUID для VLESS."
                return
            }
        case .vlessReality:
            if profile.uuid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                validationError = "Укажи UUID для VLESS."
                return
            }
            if profile.realityPublicKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                validationError = "Укажи Public Key (pbk) для REALITY."
                return
            }
        }
        if isNew {
            profile.id = URIParser.makeUniqueSlug(from: profile.name, existingIds: existingIds)
        }
        onSave(profile)
    }
}
