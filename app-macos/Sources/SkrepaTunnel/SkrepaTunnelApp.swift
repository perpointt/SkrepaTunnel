import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var appState: AppState?
    var confirmedQuit: Bool = false

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Closing the window keeps the app in the Menu Bar
        return false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if confirmedQuit {
            return .terminateNow
        }
        guard let state = appState else {
            return .terminateNow
        }
        Task { @MainActor in
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Закрыть SkrepaTunnel?"
            alert.informativeText = "При закрытии VPN и Kill Switch будут полностью отключены, все фоновые процессы остановлены, а сеть вернётся в обычный режим."
            alert.addButton(withTitle: "Закрыть и всё отключить")
            alert.addButton(withTitle: "Отмена")

            if alert.runModal() == .alertFirstButtonReturn {
                self.confirmedQuit = true
                if state.helperInstalled {
                    _ = await state.runCtl(["emergency-off"])
                }
                sender.reply(toApplicationShouldTerminate: true)
            } else {
                sender.reply(toApplicationShouldTerminate: false)
            }
        }
        return .terminateLater
    }
}

@main
enum SkrepaTunnelEntry {
    static func main() {
        let args = CommandLine.arguments
        if args.contains("--build-config") || args.contains("--list-profiles") {
            let code = ConfigBuilder.runCLI(arguments: args)
            Foundation.exit(code)
        }
        SkrepaTunnelApp.main()
    }
}

struct SkrepaTunnelApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var state = AppState()

    var body: some Scene {
        Window("SkrepaTunnel", id: "main") {
            MainContentView()
                .environmentObject(state)
                .frame(minWidth: 880, minHeight: 620)
                .onAppear {
                    appDelegate.appState = state
                }
        }
        .defaultSize(width: 980, height: 690)

        MenuBarExtra {
            MenuBarView()
                .environmentObject(state)
                .onAppear {
                    appDelegate.appState = state
                }
        } label: {
            Image(systemName: menuBarIconName)
        }
    }

    private var menuBarIconName: String {
        if state.status.vpnRunning && state.status.killSwitchEnabled {
            return "lock.shield.fill"
        }
        if state.status.vpnRunning {
            return "checkmark.shield.fill"
        }
        if state.status.killSwitchEnabled {
            return "exclamationmark.shield.fill"
        }
        return "shield.slash"
    }
}

struct MainContentView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        NavigationSplitView {
            List(SidebarTab.allCases, selection: $state.selectedTab) { tab in
                Label(tab.rawValue, systemImage: tab.icon)
                    .tag(tab)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 195, ideal: 210, max: 240)
            .safeAreaInset(edge: .bottom) {
                sidebarFooter
            }
        } detail: {
            ZStack(alignment: .bottom) {
                Group {
                    switch state.selectedTab {
                    case .dashboard: DashboardView()
                    case .rules: RulesView()
                    case .connections: ConnectionsView()
                    case .servers: ServersView()
                    case .help: HelpDiagnosticsView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                if let toast = state.toast {
                    HStack(spacing: 8) {
                        Image(systemName: toast.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        Text(toast.text)
                            .font(.callout)
                            .lineLimit(2)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .foregroundStyle(.white)
                    .background(toast.isError ? Color.red.opacity(0.92) : Color.green.opacity(0.90))
                    .clipShape(Capsule())
                    .shadow(radius: 6)
                    .padding(.bottom, 16)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.2), value: state.toast)
        }
    }

    private var sidebarFooter: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            HStack(spacing: 8) {
                Circle()
                    .fill(state.status.vpnRunning ? Color.green : (state.status.killSwitchEnabled ? Color.orange : Color.gray))
                    .frame(width: 9, height: 9)
                Text(state.status.vpnRunning ? "Подключено" : "Отключено")
                    .font(.caption.weight(.semibold))
                Spacer()
                if state.status.killSwitchEnabled {
                    Image(systemName: "lock.fill")
                        .font(.caption)
                        .foregroundStyle(.blue)
                        .help("Kill Switch включён")
                }
            }
            if let ip = state.ipResult?.ip, state.status.vpnRunning {
                Text("IP: \(ip)")
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}
