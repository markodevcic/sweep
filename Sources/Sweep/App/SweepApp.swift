import SwiftUI
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate {
    var hotKey: HotKey?
    var menuBar: MenuBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let state = AppState.shared else { return }
        menuBar = MenuBarController(state: state)
        hotKey = HotKey {
            Task { @MainActor in
                state.quickClean()
                state.openMain(.cleaning)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// ⌘Q keeps Sweep in the menu bar while its icon is on. Quit Sweep in the menu bar, a
    /// restart, logging out, the Dock's Quit and scripts still quit (they send a quit event).
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if QuitGate.allowed || !Prefs.menuBarIcon || menuBar == nil { return .terminateNow }
        if let event = NSAppleEventManager.shared().currentAppleEvent,
           event.eventClass == kCoreEventClass, event.eventID == kAEQuitApplication {
            return .terminateNow
        }
        menuBar?.keepRunning()
        return .terminateCancel
    }

    /// Opening Sweep again while it runs in the menu bar brings the window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { AppState.shared?.openMain(nil) }
        return false
    }
}

@main
struct SweepApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var state: AppState

    init() {
        CLI.runIfRequested()
        Fonts.register()
        // The window always opens at launch, even if Sweep last quit from the menu bar with it closed.
        UserDefaults.standard.set(true, forKey: "ApplePersistenceIgnoreState")
        UNUserNotificationCenter.current().delegate = NotificationRouter.shared
        let state = AppState()
        AppState.shared = state
        _state = State(initialValue: state)
    }

    var body: some Scene {
        Window("Sweep", id: "main") {
            RootView()
                .environment(state)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1200, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .appInfo) { CheckForUpdatesCommand(state: state) }
            CommandMenu("Clean") {
                Button("Smart Scan") { state.startScan() }.keyboardShortcut("r")
                Button("Quick Clean") { state.quickClean() }.keyboardShortcut("k", modifiers: [.command, .option])
                Divider()
                Button("Empty Trash") { state.emptyTrash() }
            }
        }
    }
}
