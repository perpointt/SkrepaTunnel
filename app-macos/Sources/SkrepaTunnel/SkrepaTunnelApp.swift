import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var appState: AppState?
    weak var mainWindow: NSWindow?
    var openMainWindowAction: (() -> Void)?

    private var confirmedQuit: Bool = false
    private var explicitMenuBarQuit: Bool = false
    private var isSystemPowerOff: Bool = false
    private var windowCloseObserver: NSObjectProtocol?
    private var powerOffObserver: NSObjectProtocol?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Closing the window keeps the app alive in the Menu Bar with VPN running
        return false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        windowCloseObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self,
                  let closedWindow = note.object as? NSWindow,
                  closedWindow === self.mainWindow else {
                return
            }
            // Hide from Dock / Cmd+Tab once the main window closes; keep Menu Bar icon & VPN running
            DispatchQueue.main.async {
                if !(self.mainWindow?.isVisible ?? false) {
                    NSApp.setActivationPolicy(.accessory)
                }
            }
        }

        powerOffObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willPowerOffNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.isSystemPowerOff = true
        }
    }

    deinit {
        if let obs = windowCloseObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        if let obs = powerOffObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
        }
    }

    func registerMainWindow(_ window: NSWindow) {
        if mainWindow !== window {
            mainWindow = window
        }
    }

    @MainActor
    func showMainWindow() {
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
        DispatchQueue.main.async {
            if let openAction = self.openMainWindowAction {
                openAction()
            } else {
                self.mainWindow?.makeKeyAndOrderFront(nil)
            }
            NSApp.activate(ignoringOtherApps: true)
            self.mainWindow?.makeKeyAndOrderFront(nil)
        }
    }

    @MainActor
    func hideToMenuBar() {
        mainWindow?.close()
        DispatchQueue.main.async {
            if !(self.mainWindow?.isVisible ?? false) {
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }

    @MainActor
    func requestExplicitQuit() {
        explicitMenuBarQuit = true
        NSApplication.shared.terminate(nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Task { @MainActor in
            self.showMainWindow()
        }
        return true
    }

    private func isSystemLogoutOrShutdownEvent() -> Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              let reason = event.attributeDescriptor(forKeyword: AEKeyword(0x7768793F)) // 'why?' (kAEQuitReason)
        else {
            return false
        }
        let code = reason.enumCodeValue
        let systemCodes: Set<OSType> = [
            0x6C6F676F, // 'logo' kAELogOut
            0x726C676F, // 'rlgo' kAEReallyLogOut
            0x73646C67, // 'sdlg' kAEShowShutdownDialog
            0x73687574, // 'shut' kAEShutDown
            0x72646C67, // 'rdlg' kAEShowRestartDialog
            0x72657374, // 'rest' kAERestart
        ]
        return systemCodes.contains(code)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if confirmedQuit || isSystemPowerOff || isSystemLogoutOrShutdownEvent() {
            return .terminateNow
        }

        // Cmd+Q / Dock Quit hides the window to the Menu Bar so VPN keeps running
        // until the user explicitly chooses "Выйти" from the Menu Bar icon.
        if !explicitMenuBarQuit {
            Task { @MainActor in
                self.hideToMenuBar()
            }
            return .terminateCancel
        }

        explicitMenuBarQuit = false

        guard let state = appState else {
            return .terminateNow
        }

        Task { @MainActor in
            await state.refreshStatus()
            let needsStop = state.status.vpnRunning || state.status.killSwitchEnabled
            if !needsStop {
                self.confirmedQuit = true
                sender.reply(toApplicationShouldTerminate: true)
                return
            }

            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Выйти из SkrepaTunnel?"
            alert.informativeText = "При выходе VPN и Kill Switch будут полностью отключены, все фоновые процессы остановлены, а сеть вернётся в обычный режим."
            alert.addButton(withTitle: "Выйти и отключить VPN")
            alert.addButton(withTitle: "Отмена")

            if alert.runModal() == .alertFirstButtonReturn {
                self.confirmedQuit = true
                if state.helperInstalled {
                    _ = await state.runCtl(["emergency-off"])
                }
                sender.reply(toApplicationShouldTerminate: true)
            } else {
                if !(self.mainWindow?.isVisible ?? false) {
                    NSApp.setActivationPolicy(.accessory)
                }
                sender.reply(toApplicationShouldTerminate: false)
            }
        }
        return .terminateLater
    }
}

/// Captures the backing NSWindow of the main SwiftUI Window scene without overriding its delegate.
struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            if let window = view.window {
                onWindow(window)
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            if let window = nsView.window {
                onWindow(window)
            }
        }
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
            MainContentView(appDelegate: appDelegate)
                .environmentObject(state)
                .frame(minWidth: 880, minHeight: 620)
                .background(WindowAccessor { window in
                    appDelegate.registerMainWindow(window)
                })
                .onAppear {
                    appDelegate.appState = state
                }
        }
        .defaultSize(width: 980, height: 690)

        MenuBarExtra {
            MenuBarView(appDelegate: appDelegate)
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
    @Environment(\.openWindow) private var openWindow
    let appDelegate: AppDelegate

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
        .onAppear {
            appDelegate.openMainWindowAction = { openWindow(id: "main") }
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
