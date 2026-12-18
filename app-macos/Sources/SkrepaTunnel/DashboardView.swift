import AppKit
import SwiftUI

struct DashboardView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !state.helperInstalled {
                    helperInstallBanner
                }

                if state.profilesFile.profiles.isEmpty {
                    addFirstServerBanner
                }

                heroConnectionCard
                transportSelectorCard
                exitIpCard
                killSwitchCard
                recoveryCard
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .navigationTitle("Подключение")
    }

    // MARK: - Helper Not Installed Banner (1-click GUI setup)

    private var helperInstallBanner: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Image(systemName: "wrench.and.screwdriver.fill")
                        .foregroundStyle(.orange)
                    Text("Нужна быстрая настройка системы")
                        .font(.headline)
                }
                Text("Один раз запросит пароль Mac, чтобы установить сетевой драйвер VPN и Kill Switch.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                Task { await state.installSystemHelperViaGUI() }
            } label: {
                if state.isBusy {
                    ProgressView().controlSize(.small)
                } else {
                    Label("Настроить систему", systemImage: "checkmark.shield")
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
            .disabled(state.isBusy)
        }
        .padding(16)
        .background(Color.orange.opacity(0.10))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.orange.opacity(0.35), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var addFirstServerBanner: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Image(systemName: "server.rack")
                        .foregroundStyle(.blue)
                    Text("Серверы ещё не добавлены")
                        .font(.headline)
                }
                Text("Добавь свой сервер вручную или вставь готовую ссылку (hy2://, vless://, anytls://).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Добавить сервер") {
                state.selectedTab = .servers
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(16)
        .background(Color.blue.opacity(0.08))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.blue.opacity(0.30), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Hero Card

    private var heroConnectionCard: some View {
        let isOn = state.status.vpnRunning
        let blockedByKS = !isOn && state.status.killSwitchEnabled

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 16) {
                ZStack {
                    Circle()
                        .fill(statusColor.opacity(0.16))
                        .frame(width: 52, height: 52)
                    Image(systemName: statusIcon)
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(statusColor)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(statusTitle)
                        .font(.title2.bold())
                    Text(statusSubtitle)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    Task { await state.toggleVPN() }
                } label: {
                    HStack(spacing: 8) {
                        if state.isBusy {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: isOn ? "power" : "play.fill")
                        }
                        Text(isOn ? "Выключить VPN" : "Включить VPN")
                            .fontWeight(.semibold)
                    }
                    .frame(minWidth: 148)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(isOn ? .red : .accentColor)
                .disabled(state.isBusy || !state.helperInstalled)
            }

            Divider()

            HStack(spacing: 24) {
                metaBadge(label: "Сеть", value: "\(state.status.networkService) (\(state.status.activeInterface))")
                metaBadge(label: "DNS роутера", value: state.status.directDns.isEmpty ? "авто" : state.status.directDns)
                metaBadge(label: "Режим", value: "Только сайты из списка")
            }

            if blockedByKS {
                HStack(spacing: 8) {
                    Image(systemName: "lock.fill")
                        .foregroundStyle(.orange)
                    Text("Интернет заблокирован Kill Switch. Включи VPN или отключи Kill Switch ниже.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                .padding(10)
                .background(Color.orange.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.08), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Transport Selector Card

    private var transportSelectorCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Сервер", systemImage: "arrow.triangle.branch")
                    .font(.headline)
                Spacer()
                if state.status.clashApiUp {
                    Text("Переключается на лету")
                        .font(.caption)
                        .foregroundStyle(.green)
                }
            }

            if state.status.clashApiUp && !state.availableOutbounds.isEmpty {
                Picker("Сервер", selection: Binding(
                    get: { state.activeOutboundTag },
                    set: { newTag in
                        guard !newTag.isEmpty, newTag != state.activeOutboundTag else { return }
                        Task { await state.selectOutbound(newTag) }
                    }
                )) {
                    ForEach(state.availableOutbounds, id: \.self) { tag in
                        Text(state.profileDisplayName(for: tag)).tag(tag)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(maxWidth: 420)
            } else {
                HStack(spacing: 6) {
                    Text("Основной:")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Text(state.profileDisplayName(for: state.profilesFile.defaultProfileId))
                        .font(.callout.weight(.medium))
                }
            }
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.08), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Exit IP Card

    private var exitIpCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Внешний IP", systemImage: "globe.europe.africa.fill")
                    .font(.headline)
                Spacer()
                Button {
                    Task { await state.checkExitIP() }
                } label: {
                    if state.checkingIP {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Проверить IP", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(state.checkingIP)
            }

            if let res = state.ipResult {
                HStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("IP-адрес")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(res.ip)
                            .font(.system(.title3, design: .monospaced).bold())
                            .textSelection(.enabled)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Локация")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(res.city.isEmpty ? res.country : "\(res.country), \(res.city)")
                            .font(.callout.weight(.medium))
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Провайдер")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(res.asn.isEmpty ? res.isp : res.asn)
                            .font(.callout)
                            .lineLimit(1)
                    }

                    Spacer()

                    if !res.isHosting && !res.isProxy {
                        Label("Чистый ISP", systemImage: "checkmark.seal.fill")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.green)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.green.opacity(0.12))
                            .clipShape(Capsule())
                    } else {
                        Label("Дата-центр", systemImage: "exclamationmark.triangle.fill")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.orange.opacity(0.14))
                            .clipShape(Capsule())
                    }
                }
                .padding(.top, 4)
            } else {
                Text("Нажми «Проверить IP», чтобы увидеть адрес, который видят зарубежные сайты.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.08), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - PF Kill Switch Card

    private var killSwitchCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Kill Switch", systemImage: "lock.shield.fill")
                    .font(.headline)
                Spacer()
                Toggle("", isOn: Binding(
                    get: { state.status.killSwitchEnabled },
                    set: { newValue in
                        Task { await state.setKillSwitch(newValue) }
                    }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .disabled(state.isBusy || !state.helperInstalled)
            }

            Text("Блокирует выход в интернет, если VPN выключен или оборвался — реальный IP не утечёт. Чтобы выйти в сеть без VPN, сначала выключи Kill Switch.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .background(state.status.killSwitchEnabled ? Color.blue.opacity(0.07) : Color(nsColor: .controlBackgroundColor))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(state.status.killSwitchEnabled ? Color.blue.opacity(0.35) : Color.primary.opacity(0.08), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Network Recovery Card

    private var recoveryCard: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Label("Восстановить сеть", systemImage: "lifepreserver")
                    .font(.headline)
                Text("Кнопка на случай сбоя: выключает VPN, снимает Kill Switch и сбрасывает DNS на стандартный.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(role: .destructive) {
                Task { await state.emergencyReset() }
            } label: {
                Text("Сбросить")
            }
            .buttonStyle(.bordered)
            .tint(.red)
            .disabled(state.isBusy || !state.helperInstalled)
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.08), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Helpers

    private var statusColor: Color {
        if state.status.vpnRunning { return .green }
        if state.status.killSwitchEnabled { return .orange }
        return .secondary
    }

    private var statusIcon: String {
        if state.status.vpnRunning { return "checkmark.shield.fill" }
        if state.status.killSwitchEnabled { return "lock.shield.fill" }
        return "shield.slash"
    }

    private var statusTitle: String {
        if state.status.vpnRunning { return "Подключено" }
        if state.status.killSwitchEnabled { return "Отключено · Kill Switch активен" }
        return "Отключено"
    }

    private var statusSubtitle: String {
        if state.status.vpnRunning {
            let active = state.profileDisplayName(for: state.activeOutboundTag.isEmpty ? state.profilesFile.defaultProfileId : state.activeOutboundTag)
            return active
        }
        if state.status.killSwitchEnabled {
            return "Выход в интернет заблокирован до включения VPN"
        }
        return "Обычное подключение без VPN"
    }

    private func metaBadge(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.weight(.medium))
        }
    }
}
