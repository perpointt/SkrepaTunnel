import AppKit
import SwiftUI

struct MenuBarView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.openWindow) private var openWindow
    let appDelegate: AppDelegate

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(statusLine)
                .font(.headline)

            if let ip = state.ipResult?.ip, state.status.vpnRunning {
                Text("IP: \(ip)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !state.activeOutboundTag.isEmpty && state.status.vpnRunning {
                Text(state.profileDisplayName(for: state.activeOutboundTag))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            Button(state.status.vpnRunning ? "Выключить VPN" : "Включить VPN") {
                Task { await state.toggleVPN() }
            }
            .disabled(state.isBusy || !state.helperInstalled)

            Button(state.status.killSwitchEnabled ? "Выключить Kill Switch" : "Включить Kill Switch") {
                Task { await state.setKillSwitch(!state.status.killSwitchEnabled) }
            }
            .disabled(state.isBusy || !state.helperInstalled)

            if state.status.clashApiUp && !state.availableOutbounds.isEmpty {
                Menu("Сервер") {
                    ForEach(state.availableOutbounds, id: \.self) { tag in
                        Button {
                            Task { await state.selectOutbound(tag) }
                        } label: {
                            if tag == state.activeOutboundTag {
                                Label(state.profileDisplayName(for: tag), systemImage: "checkmark")
                            } else {
                                Text(state.profileDisplayName(for: tag))
                            }
                        }
                    }
                }
            }

            Divider()

            Button("Открыть SkrepaTunnel") {
                appDelegate.openMainWindowAction = { openWindow(id: "main") }
                appDelegate.showMainWindow()
            }

            Button("Восстановить сеть") {
                Task { await state.emergencyReset() }
            }
            .disabled(!state.helperInstalled)

            Divider()

            Button("Выйти") {
                appDelegate.requestExplicitQuit()
            }
        }
    }

    private var statusLine: String {
        if state.status.vpnRunning && state.status.killSwitchEnabled {
            return "🟢 Подключено · Kill Switch"
        }
        if state.status.vpnRunning {
            return "🟢 Подключено"
        }
        if state.status.killSwitchEnabled {
            return "🛡 Kill Switch блокирует сеть"
        }
        return "⚪️ Отключено"
    }
}
