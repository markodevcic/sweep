import AppKit
import SwiftUI

/// Design-check mode: `Sweep.app/Contents/MacOS/Sweep --demo [cleaning|menubar|autoclean]`.
/// Fills History with sample entries and can play a simulated cleanup. `menubar` opens the menu
/// bar panel and keeps it open; `autoclean` plays a weekly Quick Clean in it.
/// Everything stays in memory: nothing is saved and no file is touched.
enum Demo {
    static let enabled = CommandLine.arguments.contains("--demo")
    static let cleaning = enabled && CommandLine.arguments.contains("cleaning")
    static let menuBar = enabled && (CommandLine.arguments.contains("menubar") || CommandLine.arguments.contains("autoclean"))
    static let autoClean = enabled && CommandLine.arguments.contains("autoclean")

    private static let gb: Double = 1_000_000_000

    static var history: [HistoryEntry] {
        let day = Date()
        func line(_ t: String, _ c: CategoryID, _ g: Double) -> HistoryEntry.Line {
            .init(title: t, category: c, size: Int64(g * gb), ok: true, error: nil)
        }
        return [
            HistoryEntry(date: day, scope: "Picked from Review and Caution", mode: .permanent,
                         freeBefore: Int64(87 * gb), freeAfter: Int64(195 * gb), lines: [
                line("CoreDevice DeviceFS", .simulators, 40), line("Dead simulators", .simulators, 20),
                line("Git worktrees", .worktrees, 14), line("Claude VM bundle", .aiTools, 11),
                line("Codex sessions", .aiTools, 10.3), line("FVM versions", .sdks, 6.9),
                line("Docker images", .containers, 4.4), line("Windows 11 ARM ISO", .installers, 1.4),
            ]),
            HistoryEntry(date: day.addingTimeInterval(-3600), scope: "All safe items", mode: .permanent,
                         freeBefore: Int64(3.4 * gb), freeAfter: Int64(87 * gb), lines: [
                line("Xcode DerivedData", .xcode, 28), line("Projects · build", .projects, 23.9),
                line("Spotify cache", .appCaches, 11), line("Gradle caches", .devTools, 11),
                line("Docker build cache", .containers, 9.7),
            ]),
        ]
    }

    /// A weekly Quick Clean, faked like `playCleaning`.
    @MainActor
    static func playAutoClean(in state: AppState) {
        let rows: [(String, CategoryID, Double, Preset)] = [
            ("Xcode DerivedData", .xcode, 9.4, .derivedData), ("Project build folders", .projects, 6.2, .buildFolders),
            ("Dev tool caches", .devTools, 2.7, .toolCaches),
        ]
        let items = rows.enumerated().map { i, r in
            CleanupItem(id: "auto\(i)", category: r.1, title: r.0, note: "", location: "", size: Int64(r.2 * gb),
                        risk: .safe, preset: r.3, action: .paths([]))
        }
        playCleaning(in: state, items: items, origin: .schedule, step: 1600)
    }

    /// A cleanup run whose progress is faked with timers. It never calls the Cleaner.
    @MainActor
    static func playCleaning(in state: AppState, items given: [CleanupItem], origin: CleaningRun.Origin, step: Int = 450) {
        let run = CleaningRun(phase: .cleaning, items: given, mode: state.deleteMode, scope: "Demo", freeBefore: state.disk.free)
        run.origin = origin
        state.cleaning = run
        if origin == .schedule { state.lastAutoRun = run }
        Task { @MainActor in
            run.started = Date()
            for (i, item) in given.enumerated() {
                if run.stopRequested { break }
                run.statuses[i] = .running
                run.current = item.title
                try? await Task.sleep(for: .milliseconds(step))
                run.statuses[i] = .ok
                run.cleaned += item.size
                if run.mode == .trash { run.trashedBytes += item.size }
            }
            run.phase = .done
            run.finished = Date()
            run.freeAfter = run.mode == .trash ? run.freeBefore : run.freeBefore + run.cleaned
            if origin == .schedule { state.notifyWeekly(run) }
        }
    }

    /// A cleanup run whose progress is faked with timers. It never calls the Cleaner.
    @MainActor
    static func playCleaning(in state: AppState) {
        let rows: [(String, CategoryID, Double)] = [
            ("Quit Spotify", .appCaches, 0), ("Xcode DerivedData", .xcode, 28), ("iPhone 17 Pro · iOS 26.1", .simulators, 13),
            ("iPad Pro 11 · iOS 26.1", .simulators, 7), ("atlas-mobile / build", .projects, 11.3),
            ("atlas-mobile / .dart_tool", .projects, 5.4), ("tempo / build", .projects, 3.8),
            ("pricely / build", .projects, 2.3), ("reader / build", .projects, 0.7), ("Spotify cache", .appCaches, 11),
            ("SwiftPM · Google · CocoaPods", .appCaches, 1.8), ("Gradle caches", .devTools, 11),
            ("Docker build cache", .containers, 12.4), ("Clear temp files", .trashLogs, 0),
        ]
        let items = rows.enumerated().map { i, r in
            CleanupItem(id: "demo\(i)", category: r.1, title: r.0, note: "", location: "", size: Int64(r.2 * gb),
                        risk: .safe, action: .paths([]))
        }
        let run = CleaningRun(phase: .cleaning, items: items, mode: .permanent, scope: "Demo", freeBefore: Int64(3.4 * gb))
        state.cleaning = run
        state.screen = .cleaning
        Task { @MainActor in
            run.started = Date()
            for (i, item) in items.enumerated() {
                run.statuses[i] = .running
                run.current = item.title
                try? await Task.sleep(for: .milliseconds(780))
                run.statuses[i] = .ok
                run.cleaned += item.size
            }
            run.phase = .done
            run.finished = Date()
            run.freeAfter = run.freeBefore + run.cleaned
        }
    }
}
