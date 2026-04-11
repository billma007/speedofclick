import SwiftUI
import WidgetKit
import AppKit
import Darwin

/// Process-wide gate that limits true termination to explicit quit actions.
final class TerminationGate {
    static let shared = TerminationGate()
    private init() {}

    var allowTerminate = false
}

/// AppKit delegate used for lifecycle coordination that SwiftUI scenes do not expose directly.
final class AppLifecycleDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Keep the app menu-bar-first while still allowing main-window activation.
        NSApp.setActivationPolicy(.accessory)
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            if let target = NSApp.windows.first(where: { $0.canBecomeMain }) {
                target.makeKeyAndOrderFront(nil)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if TerminationGate.shared.allowTerminate {
            TerminationGate.shared.allowTerminate = false
            return .terminateNow
        }

        // Block implicit termination paths and hide instead.
        NSApp.hide(nil)
        return .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        StorageManager.shared.flush()
    }
}

private struct StatusBarMenuContent: View {
    @Environment(\.openWindow) private var openWindow
    let openPanelTitle: String
    let quitTitle: String
    let onOpenPanel: () -> Void
    let onQuit: () -> Void

    var body: some View {
        Button(openPanelTitle) {
            onOpenPanel()
            NSApp.unhide(nil)
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
            DispatchQueue.main.async {
                let mainWindows = NSApp.windows.filter { $0.canBecomeMain }
                if let target = mainWindows.first {
                    target.orderFrontRegardless()
                    target.makeKeyAndOrderFront(nil)
                } else {
                    openWindow(id: "main")
                }
            }
        }
        .keyboardShortcut("o")

        Divider()

        Button(quitTitle) {
            onQuit()
        }
        .keyboardShortcut("q")
    }
}

@main
struct speedofclickApp: App {
    @NSApplicationDelegateAdaptor(AppLifecycleDelegate.self) private var lifecycleDelegate
    @StateObject private var permissionsManager = PermissionsManager()
    @ObservedObject private var dataManager = TypingDataManager.shared
    @AppStorage(L10n.overrideKey) private var languageOverride: String = L10n.AppLanguage.system.rawValue

    init() {
#if DEBUG
        // Allow Xcode Debug runs to replace stale local instances and attach to the fresh build.
        if ProcessInfo.processInfo.environment["XCODE_VERSION_ACTUAL"] != nil {
            if !SingleInstanceGuard.shared.acquire() {
                SingleInstanceGuard.shared.terminateOtherInstances()
                usleep(250_000)
                _ = SingleInstanceGuard.shared.acquire()
            }
            return
        }
#endif

        guard SingleInstanceGuard.shared.acquire() else {
            SingleInstanceGuard.shared.activateExistingInstance()
            exit(EXIT_SUCCESS)
        }
    }
    
    var body: some Scene {
        WindowGroup(id: "main") {
            if permissionsManager.isTrusted {
                ContentView()
                    .id(languageOverride)
                    .onAppear {
                        syncLanguageOverride()
                        // Start monitoring and data updates as soon as UI is available.
                        EventMonitor.shared.startMonitoring()
                        dataManager.startUpdating()
                    }
            } else {
                PermissionsView(permissionsManager: permissionsManager)
                    .id(languageOverride)
                    .onAppear {
                        syncLanguageOverride()
                    }
            }
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandMenu(L10n.text("menu.language")) {
                ForEach(L10n.AppLanguage.allCases) { option in
                    Button {
                        languageOverride = option.rawValue
                        applyLanguageOverride(option.rawValue)
                    } label: {
                        if languageOverride == option.rawValue {
                            Label(L10n.text(option.titleKey), systemImage: "checkmark")
                        } else {
                            Text(L10n.text(option.titleKey))
                        }
                    }
                }
            }

            CommandGroup(after: .help) {
                Button(L10n.text("menu.help.open")) {
                    showHelpPanel()
                }
            }
        }
        
        // Menu-bar entry point.
        MenuBarExtra {
            StatusBarMenuContent(
                openPanelTitle: L10n.text("menu.open_panel"),
                quitTitle: L10n.text("menu.quit"),
                onOpenPanel: {
                    NSApp.setActivationPolicy(.accessory)
                },
                onQuit: {
                    TerminationGate.shared.allowTerminate = true
                    NSApplication.shared.terminate(nil)
                }
            )
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "keyboard")
                Text(dataManager.liveSpeedStr)
                    .monospacedDigit()
            }
        }
    }

    private func syncLanguageOverride() {
        guard L10n.AppLanguage(rawValue: languageOverride) != nil else {
            languageOverride = L10n.AppLanguage.system.rawValue
            applyLanguageOverride(languageOverride)
            return
        }

        let suiteValue = UserDefaults(suiteName: SharedConstants.appGroupIdentifier)?.string(forKey: L10n.overrideKey)
        if suiteValue != languageOverride {
            L10n.persistLanguageOverride(languageOverride)
        }
    }

    private func applyLanguageOverride(_ rawValue: String) {
        L10n.persistLanguageOverride(rawValue)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func showHelpPanel() {
        let alert = NSAlert()
        alert.messageText = L10n.text("help.title")
        alert.informativeText = L10n.text("help.body")
        alert.alertStyle = .informational
        alert.addButton(withTitle: L10n.text("help.ok"))
        alert.runModal()
    }
}
