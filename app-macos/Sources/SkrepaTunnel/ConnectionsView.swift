import SwiftUI

enum ConnectionFilter: String, CaseIterable, Identifiable {
    case all = "Все"
    case direct = "Напрямую"
    case vpn = "VPN"

    var id: String { rawValue }
}

struct ConnectionsView: View {
    @EnvironmentObject var state: AppState
    @State private var filter: ConnectionFilter = .all
    @State private var searchText: String = ""

    var filteredConnections: [ClashConnection] {
        state.connections.filter { conn in
            switch filter {
            case .all: break
            case .direct: if !conn.isDirect { return false }
            case .vpn: if conn.isDirect { return false }
            }
            if !searchText.isEmpty {
                let hay = "\(conn.displayHost) \(conn.processDisplay) \(conn.primaryChain) \(conn.rulePayload)"
                if !hay.localizedCaseInsensitiveContains(searchText) { return false }
            }
            return true
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Если сайт или сервер не открывается — выбери «Напрямую», повтори попытку и нажми «+ В VPN» рядом с доменом или IP.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: 10) {
                    Picker("", selection: $filter) {
                        ForEach(ConnectionFilter.allCases) { f in
                            Text(f.rawValue).tag(f)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 260)

                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("Поиск домена или приложения…", text: $searchText)
                            .textFieldStyle(.plain)
                        if !searchText.isEmpty {
                            Button { searchText = "" } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(6)
                    .background(Color(nsColor: .controlBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 8))

                    Button {
                        state.connectionsPaused.toggle()
                    } label: {
                        Label(state.connectionsPaused ? "Продолжить" : "Пауза",
                              systemImage: state.connectionsPaused ? "play.fill" : "pause.fill")
                    }

                    Button {
                        Task { await state.refreshClashConnections() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help("Обновить")
                }

                HStack(spacing: 18) {
                    Label("Активных: \(filteredConnections.count)", systemImage: "dot.radiowaves.left.and.right")
                    Label("Скачано: \(Formatters.bytes(state.downloadTotal))", systemImage: "arrow.down")
                    Label("Отправлено: \(Formatters.bytes(state.uploadTotal))", systemImage: "arrow.up")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 10)

            Divider()

            if !state.status.vpnRunning {
                ContentUnavailableView(
                    "VPN выключен",
                    systemImage: "network.slash",
                    description: Text("Включи VPN, чтобы видеть текущие соединения.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredConnections.isEmpty {
                ContentUnavailableView(
                    "Соединений нет",
                    systemImage: "magnifyingglass",
                    description: Text("Открой сайт в браузере или измени фильтр.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(filteredConnections) { conn in
                    connectionRow(conn)
                }
                .listStyle(.inset)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .navigationTitle("Соединения")
        .onAppear {
            if state.status.clashApiUp {
                Task { await state.refreshClashConnections() }
            }
        }
    }

    private func connectionRow(_ conn: ClashConnection) -> some View {
        let host = conn.metadata.host
        let rawTarget: String
        let buttonLabel: String
        let alreadyInVpn: Bool

        if !host.isEmpty {
            if let cidr = Formatters.normalizeIPOrCIDR(host) {
                rawTarget = cidr
                buttonLabel = host
                alreadyInVpn = state.rules.vpnIpCidrs.contains(cidr)
            } else {
                let suggested = Formatters.suggestedRootDomain(host)
                rawTarget = suggested
                buttonLabel = suggested
                alreadyInVpn = !suggested.isEmpty && state.rules.vpnDomainSuffixes.contains(suggested)
            }
        } else if !conn.metadata.destinationIP.isEmpty,
                  let cidr = Formatters.normalizeIPOrCIDR(conn.metadata.destinationIP) {
            rawTarget = cidr
            buttonLabel = conn.metadata.destinationIP
            alreadyInVpn = state.rules.vpnIpCidrs.contains(cidr)
        } else {
            rawTarget = ""
            buttonLabel = ""
            alreadyInVpn = false
        }

        return HStack(spacing: 12) {
            Circle()
                .fill(conn.isDirect ? Color.gray : Color.green)
                .frame(width: 8, height: 8)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(conn.displayHost)
                        .font(.system(.callout, design: .monospaced).weight(.medium))
                        .lineLimit(1)
                    Text(":\(conn.metadata.destinationPort)")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    Text(conn.processDisplay)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if !conn.rule.isEmpty {
                        Text("· \(conn.rule)\(conn.rulePayload.isEmpty ? "" : ": \(conn.rulePayload)")")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                Text(conn.isDirect ? "Напрямую" : "VPN")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(conn.isDirect ? Color.secondary : Color.green)
                Text("↓ \(Formatters.bytes(conn.download))  ↑ \(Formatters.bytes(conn.upload))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if conn.isDirect && !rawTarget.isEmpty {
                Button {
                    Task { await state.addDomainToVPN(rawTarget, applyImmediately: true) }
                } label: {
                    Text(alreadyInVpn ? "В VPN" : "+ \(buttonLabel)")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(alreadyInVpn || state.isBusy)
                .help("Добавить \(buttonLabel) в VPN")
            }
        }
        .padding(.vertical, 3)
    }
}
