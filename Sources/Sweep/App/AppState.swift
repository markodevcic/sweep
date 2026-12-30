import AppKit
import SwiftUI
import Foundation
import Observation

enum Screen: Hashable {
    case overview, scan, quickClean, results, history, settings, cleaning
}

enum CategoryStatus { case queued, running, done }

struct UsageRow: Identifiable, Equatable {
    var id: String { path }
    var name: String
    var path: String
    var size: Int64
}

/// What waits in the Trash. Its space comes back only once it is emptied.
struct TrashState: Equatable {
    var count = 0
    /// Size of everything in it, only known with Full Disk Access.
    var size: Int64?
    /// What Sweep's cleanups moved there and is still there, which Sweep can delete by itself.
    var ours: Int64 = 0
    var oursCount = 0
    var ourItems: [TrashedItem] = []
}

@Observable
final class CleaningRun {
    enum Phase { case preparing, cleaning, done }
    enum Status: Equatable { case pending, running, ok, failed(String), partial(String) }
    /// Where the clean was started: the window, Clean safe items in the menu bar, Quick Clean
    /// in the menu bar, or the weekly schedule.
    enum Origin { case app, menu, quick, schedule }

    var phase: Phase
    var items: [CleanupItem]
    var statuses: [Status]
    var mode: DeleteMode
    var scope: String
    var cleaned: Int64 = 0
    var freeBefore: Int64
    var freeAfter: Int64 = 0
    var started = Date()
    var finished: Date?
    var current: String = ""
    var origin: Origin = .app
    /// Where moved items ended up in the Trash, and how much of the clean that was.
    var trashed: [TrashedItem] = []
    var trashedBytes: Int64 = 0
    /// The same per item, by its place in `items`, for History.
    var trashedByItem: [Int: [TrashedItem]] = [:]
    var freeing = false
    /// The moved items were deleted from the Trash afterwards.
    var freed = false
    var stopRequested = false
    /// Items left alone because their app was open: item title and app name.
    var skippedForApps: [(item: String, app: String)] = []
    /// Quick Clean in the menu bar looks in one preset after another: which ones, what each
    /// holds, and how many are done.
    var presets: [Preset] = []
    var presetFound: [Preset: Int64] = [:]
    var presetsDone = 0

    init(phase: Phase, items: [CleanupItem], mode: DeleteMode, scope: String, freeBefore: Int64) {
        self.phase = phase
        self.items = items
        self.statuses = items.map { _ in .pending }
        self.mode = mode
        self.scope = scope
        self.freeBefore = freeBefore
    }

    var total: Int64 { items.reduce(0) { $0 + $1.size } }
    var doneCount: Int { statuses.filter { $0 != .pending && $0 != .running }.count }
    var progress: Double { total > 0 ? min(1, Double(cleaned) / Double(total)) : (phase == .done ? 1 : 0) }
    var failedCount: Int { statuses.filter { if case .failed = $0 { return true } else { return false } }.count }
    var okCount: Int { statuses.filter { if case .ok = $0 { return true }; if case .partial = $0 { return true }; return false }.count }
    /// Part of the clean is still in the Trash, so the space isn't back yet.
    var waitingInTrash: Bool { mode == .trash && trashedBytes > 0 && !freed }

    /// Why the skipped items stayed, when open apps held every one of them: "Spotify was open".
    var skippedReason: String? {
        guard failedCount > 0, skippedForApps.count == failedCount else { return nil }
        var apps: [String] = []
        for s in skippedForApps where !apps.contains(s.app) { apps.append(s.app) }
        switch apps.count {
        case 1: return "\(apps[0]) was open"
        case 2: return "\(apps[0]) and \(apps[1]) were open"
        default: return "\(apps.count) apps were open"
        }
    }

    /// " · 1 skipped (Spotify was open)", or nothing when nothing was skipped.
    var skippedSuffix: String {
        guard failedCount > 0 else { return "" }
        return " · \(failedCount) skipped" + (skippedReason.map { " (\($0))" } ?? "")
    }

    /// Nothing went, only because items were skipped: "Spotify was open, so 1 item stayed."
    var nothingCleanedNote: String {
        (skippedReason.map { "\($0), so " } ?? "") + Fmt.items(failedCount) + " stayed."
    }
}

/// What the menu bar panel shows besides its home view.
enum MenuPanel: Equatable { case home, handoff, quit, presets, scan, confirmClean, result }

@MainActor
@Observable
final class AppState {
    /// The one instance, for the app delegate and the menu bar.
    static var shared: AppState?

    var screen: Screen = .overview
    var onboarded = Prefs.onboarded
    var disk = Disk.info()
    var fullDiskAccess = Disk.hasFullDiskAccess
    /// Full Disk Access is on in System Settings, but this process started without it.
    var fullDiskAccessNeedsRestart = false
    var trash = TrashState()

    var usage: [UsageRow] = []
    var usageLoading = false

    var scanning = false
    var scanStarted: Date?
    var scanDuration: TimeInterval?
    var categoryStatus: [CategoryID: CategoryStatus] = [:]
    var categoryFound: [CategoryID: Int64] = [:]
    var currentPath = ""
    var items: [CleanupItem] = []
    var selection: Set<String> = []
    var lastScan: Date? = Prefs.lastScan
    /// Category Results should open on, set by the scan summary.
    var resultsCategory: CategoryID?

    var cleaning: CleaningRun?
    var showConfirm = false
    var history: [HistoryEntry] = Demo.enabled ? Demo.history : HistoryStore.load()

    var quickPresets: Set<Preset> = Prefs.quickPresets {
        didSet { Prefs.quickPresets = quickPresets }
    }
    /// Items unticked under a preset on Quick Clean's page. See `CleanupItem.isSkipped`.
    var skipped: Set<String> = Prefs.skipped {
        didSet { Prefs.skipped = skipped }
    }

    func toggleSkipped(_ item: CleanupItem) {
        if skipped.contains(item.skipKey) { skipped.remove(item.skipKey) } else { skipped.insert(item.skipKey) }
    }
    var deleteMode: DeleteMode = Prefs.deleteMode
    var menuBarIcon: Bool = Prefs.menuBarIcon
    let updater = Updater()

    // MARK: Menu bar

    var menuPanel: MenuPanel = .home
    var menuVisible = false
    /// Opens the main window, optionally on a screen. Set by the menu bar controller.
    @ObservationIgnored var openMain: (Screen?) -> Void = { _ in }
    /// Drops the menu bar panel down. False when there is no menu bar icon to hang it from.
    @ObservationIgnored var showMenu: () -> Bool = { false }
    /// Captured from the main window, so the window can be opened again after it was closed.
    @ObservationIgnored var openWindowAction: OpenWindowAction?
    private var scanFromMenu = false

    // MARK: Weekly Quick Clean

    var autoClean = Prefs.autoClean {
        didSet {
            guard autoClean != oldValue else { return }
            Prefs.autoClean = autoClean
            scheduleChanged()
        }
    }
    var schedule = WeeklySchedule(weekday: Prefs.autoCleanWeekday, minutes: Prefs.autoCleanMinutes) {
        didSet {
            guard schedule != oldValue else { return }
            Prefs.autoCleanWeekday = schedule.weekday
            Prefs.autoCleanMinutes = schedule.minutes
            scheduleChanged()
        }
    }
    var autoCleanSkip: Date? = Prefs.autoCleanSkip {
        didSet { Prefs.autoCleanSkip = autoCleanSkip }
    }
    /// The last weekly run, for the notification's actions.
    var lastAutoRun: CleaningRun?
    /// The last Quick Clean started from the window or the menu bar. Its page shows it until
    /// Done there sends the page back to the presets.
    var lastQuickRun: CleaningRun?
    @ObservationIgnored var autoTimer: Timer?

    private var timer: Timer?
    private var lowDiskNotified = false

    init() {
        timer = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        NotificationRouter.shared.handle = { [weak self] kind, action in self?.notificationClicked(kind, action) }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            // A few minutes after waking, so disks and apps have settled.
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(150))
                self?.checkAutoClean()
                self?.scheduleAutoClean()
            }
        }
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let id = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
                let launched = note.name == NSWorkspace.didLaunchApplicationNotification
                Task { @MainActor in self?.appChanged(id, launched: launched) }
            }
        }
        if Prefs.autoClean && Prefs.autoCleanSince == nil { Prefs.autoCleanSince = Date() }
        scheduleAutoClean()
        Task { @MainActor [weak self] in
            // Catch a run missed while the Mac was off.
            try? await Task.sleep(for: .seconds(90))
            self?.checkAutoClean()
        }
        if Demo.autoClean {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                Demo.playAutoClean(in: self)
            }
        }
        if Demo.cleaning {
            Task { @MainActor in Demo.playCleaning(in: self) }
        }
        updater.start()
    }

    // MARK: Menu bar panel

    func menuOpened() {
        refreshDisk()
        refreshTrash()
        refreshQuickEstimate()
    }

    /// Questions don't stay open once the panel closes; scans and results do.
    func menuClosed() {
        switch menuPanel {
        case .quit, .handoff, .presets: menuPanel = .home
        case .confirmClean: menuPanel = .scan
        default: break
        }
    }

    // MARK: Disk

    func refreshDisk() {
        disk = Disk.info()
        fullDiskAccess = Disk.hasFullDiskAccess
    }

    /// Finds out whether Full Disk Access only waits for a restart.
    func checkFullDiskAccessRestart() {
        guard !Disk.hasFullDiskAccess else { fullDiskAccessNeedsRestart = false; return }
        Task { fullDiskAccessNeedsRestart = await Disk.freshProcessHasFullDiskAccess() }
    }

    /// Nothing is running that a restart would cut off.
    var canRestart: Bool { !scanning && canStartClean && !updater.isInstalling }

    func loadUsage() {
        guard !usageLoading else { return }
        usageLoading = true
        Task.detached(priority: .utility) {
            let children = FS.children(FS.home).filter { FS.isDir($0) && !FS.isSymlink($0) && !FS.isProtected($0) }
            var rows: [UsageRow] = []
            await withTaskGroup(of: UsageRow.self) { group in
                var it = children.makeIterator()
                for _ in 0..<6 { if let c = it.next() { group.addTask { await Self.row(c) } } }
                while let r = await group.next() {
                    rows.append(r)
                    let top = Array(rows.sorted { $0.size > $1.size }.prefix(8))
                    await MainActor.run { self.usage = top }
                    if let c = it.next() { group.addTask { await Self.row(c) } }
                }
            }
            await MainActor.run { self.usageLoading = false }
        }
    }

    nonisolated private static func row(_ path: String) async -> UsageRow {
        UsageRow(name: (path as NSString).lastPathComponent, path: path, size: await FS.size(path))
    }

    private func tick() {
        refreshDisk()
        Task { await updater.checkIfDue() }
        let threshold = Int64(Prefs.lowDiskGB) * 1_000_000_000
        if disk.free < threshold {
            if !lowDiskNotified {
                Notifier.post("Disk almost full", "Only \(Fmt.gb(disk.free)) free. Open Sweep to clean up.")
                lowDiskNotified = true
            }
        } else {
            lowDiskNotified = false
        }
        checkAutoClean()
    }

    // MARK: Scan

    var foundTotal: Int64 { items.filter { !$0.isBlocked }.reduce(0) { $0 + $1.size } }

    /// What is left to clean per category; follows `items`, so it drops after a cleanup.
    var foundByCategory: [CategoryID: Int64] {
        items.filter { !$0.isBlocked }.reduce(into: [:]) { $0[$1.category, default: 0] += $1.size }
    }

    func found(risk: Risk) -> Int64 {
        items.filter { !$0.isBlocked && $0.risk == risk }.reduce(0) { $0 + $1.size }
    }

    private var scanTask: Task<Void, Never>?
    private var scanID = UUID()
    var scanStopped = false

    /// `fromMenu`: started in the menu bar, which shows the progress; the window stays where it is.
    func startScan(fromMenu: Bool = false) {
        guard !scanning else { return }
        scanFromMenu = fromMenu
        let id = UUID()
        scanID = id
        scanning = true
        scanStopped = false
        scanStarted = Date()
        scanDuration = nil
        items = []
        selection = []
        categoryFound = [:]
        currentPath = ""
        categoryStatus = Dictionary(uniqueKeysWithValues: ScanEngine.displayOrder.map { ($0, .queued) })
        if !fromMenu { screen = .scan }
        scanTask = Task {
            _ = await ScanEngine.run(settings: Prefs.scanSettings(),
                onPath: { [weak self] p in if self?.scanID == id { self?.currentPath = p } },
                onCategoryStart: { [weak self] c in if self?.scanID == id { self?.categoryStatus[c] = .running } },
                onItems: { [weak self] c, found, done in
                    guard let self, self.scanID == id else { return }
                    self.items += found
                    self.categoryFound[c, default: 0] += found.filter { !$0.isBlocked }.reduce(0) { $0 + $1.size }
                    for i in found where i.risk == .safe && i.autoSelect && !i.isBlocked && !i.isSkipped { self.selection.insert(i.id) }
                    if done { self.categoryStatus[c] = .done }
                })
            guard scanID == id else { return }
            finishScan()
        }
    }

    /// Stops a running scan and keeps what was found so far.
    func stopScan() {
        guard scanning else { return }
        scanTask?.cancel()
        scanID = UUID()
        scanStopped = true
        scanFromMenu = false
        finishScan()
        if screen == .scan { screen = items.isEmpty ? .overview : .results }
    }

    private func finishScan() {
        for c in ScanEngine.displayOrder where categoryStatus[c] != .done { categoryStatus[c] = .done }
        scanning = false
        scanDuration = Date().timeIntervalSince(scanStarted ?? Date())
        lastScan = Date()
        Prefs.lastScan = lastScan
        // A whole scan measured every preset too, so Quick Clean's numbers follow it.
        if !scanStopped { setQuickItems(items.filter { $0.preset != nil && Self.quickCleanCould($0) }) }
        if scanFromMenu && !menuVisible {
            Notifier.post("Smart Scan found \(Fmt.gb(foundTotal))",
                          "Clean the safe items from the menu bar, or review everything in Sweep.", kind: "scan")
        }
        scanFromMenu = false
    }

    /// Smart Scan with its progress in the menu bar.
    func startMenuScan() {
        menuPanel = .scan
        if !scanning { startScan(fromMenu: true) }
    }

    /// What "Clean safe items" in the menu bar takes: the safe items a scan selects by itself.
    var menuSafeItems: [CleanupItem] {
        items.filter { $0.risk == .safe && $0.autoSelect && !$0.isBlocked && !$0.isSkipped }
    }

    func items(in c: CategoryID) -> [CleanupItem] {
        items.filter { $0.category == c }.sorted { $0.size > $1.size }
    }

    var categoriesWithItems: [CategoryID] {
        ScanEngine.displayOrder.filter { c in items.contains { $0.category == c } }
    }

    var selectedItems: [CleanupItem] { items.filter { selection.contains($0.id) && !$0.isBlocked } }
    var selectedTotal: Int64 { selectedItems.reduce(0) { $0 + $1.size } }

    func toggle(_ item: CleanupItem) {
        guard !item.isBlocked else { return }
        if selection.contains(item.id) { selection.remove(item.id) } else { selection.insert(item.id) }
    }

    func selectSafe(in c: CategoryID) {
        for i in items(in: c) where i.risk == .safe && !i.isBlocked { selection.insert(i.id) }
    }

    // MARK: Cleaning

    func cleanSelected() {
        let chosen = selectedItems
        guard !chosen.isEmpty else { return }
        showConfirm = false
        if Demo.enabled { Demo.playCleaning(in: self); return }
        let run = CleaningRun(phase: .cleaning, items: chosen, mode: deleteMode, scope: "Selected after scan",
                              freeBefore: Disk.info().free)
        cleaning = run
        screen = .cleaning
        Task { await execute(run, quitApps: true) }
    }

    /// No clean is running, so a Quick Clean can start.
    private var canStartClean: Bool { cleaning.map { $0.phase == .done } ?? true }

    /// Quick Clean on its own page in the window, from that page or Overview.
    func quickCleanInWindow() {
        screen = .quickClean
        guard canStartClean, !quickPresets.isEmpty else { return }
        runQuickClean()
    }

    /// Quick Clean in the menu bar panel, from its button or ⌥⌘K. With no preset picked, the
    /// presets open instead.
    func quickCleanInMenu() {
        guard canStartClean else { return }
        guard !quickPresets.isEmpty else { menuPanel = .presets; return }
        menuPanel = .result
        runQuickClean()
    }

    /// ⌥⌘K and Clean › Quick Clean: the panel drops down and Quick Clean runs there. Without
    /// the menu bar icon, it runs on its page in the window.
    func quickCleanFromShortcut() {
        if showMenu() {
            quickCleanInMenu()
        } else {
            quickCleanInWindow()
            openMain(.quickClean)
        }
    }

    /// The one Quick Clean, wherever it was started. It looks in one preset after another, then
    /// takes the Safe items it found, like the weekly run: to the Trash, or deleted if Settings
    /// say so. The window's page and the menu bar both follow it.
    private func runQuickClean() {
        let presets = Preset.allCases.filter(quickPresets.contains)
        if Demo.enabled { Demo.playQuickClean(in: self, presets: presets); return }
        let run = CleaningRun(phase: .preparing, items: [], mode: deleteMode,
                              scope: "Quick Clean · " + presets.map(\.title).joined(separator: ", "),
                              freeBefore: Disk.info().free)
        run.origin = .quick
        run.presets = presets
        cleaning = run
        lastQuickRun = run
        Task {
            var found: [CleanupItem] = []
            for p in presets {
                if run.stopRequested { break }
                let items = await ScanEngine.run(settings: Prefs.scanSettings(), onlyPresets: [p],
                                                 onPath: { path in run.current = path }, onCategoryStart: { _ in }, onItems: { _, _, _ in })
                let taken = items.filter(Self.quickCleanTakes)
                run.presetFound[p] = taken.reduce(0) { $0 + $1.size }
                run.presetsDone += 1
                found += taken
            }
            if run.stopRequested {
                quickStoppedEarly(run)
                return
            }
            run.items = found.sorted { $0.size > $1.size }
            run.statuses = run.items.map { _ in .pending }
            run.phase = .cleaning
            await execute(run, quitApps: Prefs.quitAppsWithoutAsking)
        }
    }

    /// Stopped while it was still looking: nothing was cleaned, so both places go back to the start.
    func quickStoppedEarly(_ run: CleaningRun) {
        run.phase = .done
        run.finished = Date()
        if menuPanel == .result { menuPanel = .home }
        if lastQuickRun === run { lastQuickRun = nil }
    }

    /// Safe items from the last scan, cleaned from the menu bar after the user confirmed there.
    func cleanSafeFromMenu() {
        let chosen = menuSafeItems.sorted { $0.size > $1.size }
        guard !chosen.isEmpty, cleaning.map({ $0.phase == .done }) ?? true else { return }
        menuPanel = .result
        if Demo.enabled { Demo.playCleaning(in: self, items: chosen, origin: .menu); return }
        let run = CleaningRun(phase: .cleaning, items: chosen, mode: deleteMode, scope: "Safe items from the menu bar",
                              freeBefore: Disk.info().free)
        run.origin = .menu
        cleaning = run
        Task { await execute(run, quitApps: Prefs.quitAppsWithoutAsking) }
    }

    /// Deletes what a clean moved to the Trash, and nothing else in it.
    func freeTrashed(_ run: CleaningRun) {
        guard run.waitingInTrash, !run.freeing else { return }
        if Demo.enabled { run.freed = true; run.freeAfter = run.freeBefore + run.cleaned; return }
        run.freeing = true
        let items = run.trashed
        Task {
            run.trashed = await Cleaner.deleteFromTrash(items)
            run.freeing = false
            run.freed = run.trashed.isEmpty
            refreshDisk()
            refreshTrash()
            run.freeAfter = disk.free
            guard run.freed else { trashDeleteFailed(run.trashed.count); return }
            if (run.origin == .schedule || run.origin == .quick) && !menuVisible {
                Notifier.post("Freed \(Fmt.gb(run.trashedBytes))", "\(Fmt.gb(disk.free)) free now.")
            }
        }
    }

    func execute(_ run: CleaningRun, quitApps: Bool) async {
        run.started = Date()
        for (i, item) in run.items.enumerated() {
            if run.stopRequested { break }
            run.statuses[i] = .running
            run.current = item.title
            let outcome = await Cleaner.clean(item, mode: run.mode, quitApps: quitApps)
            if outcome.ok {
                run.statuses[i] = outcome.error.map { .partial($0) } ?? .ok
                run.cleaned += item.size
                if !outcome.trashed.isEmpty {
                    run.trashed += outcome.trashed
                    run.trashedByItem[i] = outcome.trashed
                    run.trashedBytes += item.size
                }
            } else {
                let error = outcome.error ?? "Failed"
                run.statuses[i] = .failed(error)
                if error.hasSuffix(" is running") {
                    run.skippedForApps.append((item.title, String(error.dropLast(" is running".count))))
                }
            }
        }
        run.phase = .done
        run.finished = Date()
        refreshDisk()
        run.freeAfter = disk.free
        let cleanedIDs = Set(run.items.enumerated().filter {
            switch run.statuses[$0.offset] {
            case .ok, .partial: return true
            default: return false
            }
        }.map(\.element.id))
        items.removeAll { cleanedIDs.contains($0.id) }
        selection.subtract(cleanedIDs)
        quickItemsAfter(run, cleaned: cleanedIDs)

        let lines = run.items.enumerated().compactMap { i, item -> HistoryEntry.Line? in
            if run.statuses[i] == .pending || run.statuses[i] == .running { return nil }
            var ok = true, err: String?
            switch run.statuses[i] {
            case .failed(let e): ok = false; err = e
            case .partial(let e): err = e
            default: break
            }
            return HistoryEntry.Line(title: item.title, category: item.category, size: item.size, ok: ok, error: err,
                                     trashed: run.trashedByItem[i])
        }
        if !lines.isEmpty {
            history.insert(HistoryEntry(date: Date(), scope: run.scope, mode: run.mode, freeBefore: run.freeBefore,
                                        freeAfter: run.freeAfter, lines: lines), at: 0)
            if !Demo.enabled { HistoryStore.save(history) }
        }
        refreshTrash()
        switch run.origin {
        case .app:
            if !NSApp.isActive { Notifier.post("Cleaned \(Fmt.gb(run.cleaned))", "\(Fmt.gb(run.freeAfter)) free now.") }
        case .menu:
            if !menuVisible {
                Notifier.post(run.waitingInTrash ? "Moved \(Fmt.gb(run.cleaned)) to the Trash" : "Cleaned \(Fmt.gb(run.cleaned))",
                              run.waitingInTrash ? "Free the space from the menu bar." : "\(Fmt.gb(run.freeAfter)) free now.")
            }
        case .quick:
            // Not while someone is watching it, in the panel or on its page.
            if !menuVisible && !(NSApp.isActive && screen == .quickClean) { notifyQuickClean(run) }
        case .schedule:
            notifyQuickClean(run)
        }
    }

    /// Empties the whole Trash after a confirmation. Without Full Disk Access Sweep can't see
    /// into it, so Finder opens it instead.
    func emptyTrash() {
        if Demo.enabled { trash = TrashState(); return }
        guard Disk.hasFullDiskAccess else {
            NSWorkspace.shared.open(URL(fileURLWithPath: FS.trash))
            return
        }
        guard confirmDelete("Empty the Trash?", "Everything in it is deleted for good, also what Sweep didn't put there.",
                            button: "Empty Trash") else { return }
        Task {
            let outcome = await Cleaner.emptyTrash()
            refreshDisk()
            refreshTrash()
            cleaning?.freeAfter = disk.free
            if let error = outcome.error { showProblem("The Trash isn't empty yet", error + ".") }
        }
    }

    /// Deletes what all past cleanups moved to the Trash, and nothing else in it.
    func freeSweepTrash() {
        if Demo.enabled { trash = TrashState(); return }
        let t = trash
        guard t.ours > 0, confirmDelete("Delete \(Fmt.gb(t.ours)) for good?",
                                        "\(Fmt.items(t.oursCount)) from Sweep's cleanups. The rest of the Trash stays.",
                                        button: "Delete") else { return }
        Task {
            let left = await Cleaner.deleteFromTrash(t.ourItems)
            refreshDisk()
            refreshTrash()
            if !left.isEmpty { trashDeleteFailed(left.count) }
        }
    }

    private func trashDeleteFailed(_ count: Int) {
        showProblem("Some items are still in the Trash", "Sweep couldn't delete \(Fmt.items(count)). Empty the Trash in Finder to free the space.")
    }

    private func confirmDelete(_ title: String, _ text: String, button: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: button).hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func showProblem(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    // MARK: Quick Clean estimate

    /// What Quick Clean could take from every preset right now: the items `quickCleanCould` keeps,
    /// unticked ones included so its page can list them. A run takes those `quickCleanTakes` keeps.
    /// Measured by a light background scan or taken from a finished Smart Scan, then kept current
    /// as cleans take items away.
    var quickItems: [CleanupItem] = [] {
        didSet { refreshOpenHolders() }
    }
    /// When `quickItems` was measured: nil before the first time, long ago after a setting changed
    /// what a scan finds.
    var quickItemsMeasured: Date?
    var estimating = false
    /// Bumped whenever `quickItems` changes, so a measurement that started before a clean or a scan
    /// doesn't bring back what they changed.
    @ObservationIgnored private var quickItemsVersion = 0
    /// Open apps that hold one of `quickItems`, kept current as apps start and quit.
    var openHolders: Set<String> = []
    /// "Quit apps without asking" in Settings. Without it Quick Clean leaves what an open app holds.
    var quitApps = Prefs.quitAppsWithoutAsking

    func refreshTrash() {
        if Demo.enabled { trash = Demo.trash; return }
        let lines = history.flatMap(\.lines)
        let known = trash.size
        Task.detached(priority: .utility) {
            var t = TrashState(count: FS.trashCount(), size: Disk.hasFullDiskAccess ? known : nil)
            for l in lines {
                let left = (l.trashed ?? []).filter(\.isThere)
                guard !left.isEmpty else { continue }
                t.ours += l.size
                t.oursCount += 1
                t.ourItems += left
            }
            let counted = t
            await MainActor.run { self.trash = counted }
            guard Disk.hasFullDiskAccess else { return }
            let size = counted.count == 0 ? 0 : await FS.size(FS.trash, timeout: 60)
            // Nothing measured with items in it means du didn't finish.
            await MainActor.run { self.trash.size = size == 0 && counted.count > 0 ? nil : size }
        }
    }

    /// Where the numbers show: measures when there are none yet or they are older than five minutes.
    func refreshQuickEstimate() {
        if let at = quickItemsMeasured, Date().timeIntervalSince(at) < 300 { return }
        estimatePresets()
    }

    func estimatePresets() {
        guard !estimating else { return }
        estimating = true
        let version = quickItemsVersion
        Task {
            let found = await ScanEngine.run(settings: Prefs.scanSettings(), onlyPresets: Set(Preset.allCases),
                                             onPath: { _ in }, onCategoryStart: { _ in }, onItems: { _, _, _ in })
            estimating = false
            // A clean, a scan or a setting changed things while this measured: measure again from there.
            guard version == quickItemsVersion else { estimatePresets(); return }
            setQuickItems(found.filter(Self.quickCleanCould))
        }
    }

    /// A setting changed what a scan finds: measure again the next time the numbers show.
    func quickEstimateOutdated() {
        if quickItemsMeasured != nil { quickItemsMeasured = .distantPast }
        quickItemsVersion += 1
    }

    private func setQuickItems(_ found: [CleanupItem]) {
        quickItems = found
        quickItemsMeasured = Date()
        quickItemsVersion += 1
    }

    /// After a clean: what it took is gone, and a Quick Clean has just measured its presets again.
    private func quickItemsAfter(_ run: CleaningRun, cleaned: Set<String>) {
        var kept = quickItems
        if run.origin == .quick || run.origin == .schedule {
            let looked = Set(run.presets)
            // Unticked items stayed where they were.
            kept = kept.filter { item in item.isSkipped || (item.preset.map { !looked.contains($0) } ?? true) } + run.items
        }
        kept.removeAll { cleaned.contains($0.id) }
        quickItems = kept
        quickItemsVersion += 1
    }

    private func refreshOpenHolders() {
        let open = Set(quickItems.flatMap(\.quitBundleIDs)).filter(Apps.isRunning)
        if open != openHolders { openHolders = open }
    }

    /// An app started or quit: the estimate leaves out what it holds while it's open.
    func appChanged(_ bundleID: String?, launched: Bool) {
        guard let id = bundleID, quickItems.contains(where: { $0.quitBundleIDs.contains(id) }) else { return }
        if launched { openHolders.insert(id) } else { openHolders.remove(id) }
    }

    /// What Quick Clean takes from a preset now: an item an open app holds stays, unless Settings
    /// let Sweep quit the app first.
    func presetSize(_ p: Preset) -> Int64? {
        guard quickItemsMeasured != nil else { return nil }
        return quickItems.filter { $0.preset == p && !skipped.contains($0.skipKey)
                                   && (quitApps || !$0.quitBundleIDs.contains(where: openHolders.contains)) }
            .reduce(0) { $0 + $1.size }
    }

    var quickEstimate: Int64? {
        var total: Int64 = 0
        for p in quickPresets {
            guard let s = presetSize(p) else { return nil }
            total += s
        }
        return total
    }
}
