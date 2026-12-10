import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    var hotKey: HotKey?
    weak var state: AppState?

    func applicationDidFinishLaunching(_ notification: Notification) {
        hotKey = HotKey { [weak self] in
            Task { @MainActor in self?.state?.quickClean() }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

@main
struct SweepApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var state: AppState

    init() {
        CLI.runIfRequested()
        Fonts.register()
        _state = State(initialValue: AppState())
    }

    var body: some Scene {
        Window("Sweep", id: "main") {
            RootView()
                .environment(state)
                .onAppear { delegate.state = state }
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

        MenuBarExtra(isInserted: Binding(get: { state.menuBarIcon }, set: { state.menuBarIcon = $0 })) {
            MenuBarView().environment(state)
        } label: {
            Image(systemName: state.disk.usedFraction > 0.9 ? "exclamationmark.circle" : "circle.dashed")
        }
        .menuBarExtraStyle(.window)
    }
}
