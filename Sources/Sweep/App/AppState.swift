import AppKit
import Foundation
import Observation

enum Screen: Hashable {
    case overview, scan, results, history, settings, cleaning
}

enum CategoryStatus { case queued, running, done }

struct UsageRow: Identifiable, Equatable {
    var id: String { path }
    var name: String
    var path: String
    var size: Int64
}

@Observable
final class CleaningRun {
    enum Phase { case preparing, cleaning, done }
    enum Status: Equatable { case pending, running, ok, failed(String), partial(String) }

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
}

@MainActor
@Observable
final class AppState {
    var screen: Screen = .overview
    var onboarded = Prefs.onboarded
    var disk = Disk.info()
    var fullDiskAccess = Disk.hasFullDiskAccess
    /// Set once the Full Disk Access helper has been opened in this session.
    var fullDiskAccessAsked = false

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
    var deleteMode: DeleteMode = Prefs.deleteMode
    var menuBarIcon: Bool = Prefs.menuBarIcon
    let updater = Updater()

    private var timer: Timer?
    private var lowDiskNotified = false

    init() {
        timer = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        if Demo.cleaning {
            Task { @MainActor in Demo.playCleaning(in: self) }
        }
        if Demo.menuBar {
            Task { @MainActor in Demo.showMenuBarPreview(self) }
        }
        updater.start()
    }

    // MARK: Disk

    func refreshDisk() {
        disk = Disk.info()
        fullDiskAccess = Disk.hasFullDiskAccess
    }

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
        if Prefs.weeklyScan, !scanning, cleaning == nil,
           Date().timeIntervalSince(lastScan ?? .distantPast) > 7 * 86400 {
            startScan(background: true)
        }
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

    func startScan(background: Bool = false) {
        guard !scanning else { return }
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
        if !background { screen = .scan }
        scanTask = Task {
            _ = await ScanEngine.run(settings: Prefs.scanSettings(),
                onPath: { [weak self] p in if self?.scanID == id { self?.currentPath = p } },
                onCategoryStart: { [weak self] c in if self?.scanID == id { self?.categoryStatus[c] = .running } },
                onItems: { [weak self] c, found, done in
                    guard let self, self.scanID == id else { return }
                    self.items += found
                    self.categoryFound[c, default: 0] += found.filter { !$0.isBlocked }.reduce(0) { $0 + $1.size }
                    for i in found where i.risk == .safe && i.autoSelect && !i.isBlocked { self.selection.insert(i.id) }
                    if done { self.categoryStatus[c] = .done }
                })
            guard scanID == id else { return }
            finishScan(background: background)
        }
    }

    /// Stops a running scan and keeps what was found so far.
    func stopScan() {
        guard scanning else { return }
        scanTask?.cancel()
        scanID = UUID()
        scanStopped = true
        finishScan(background: false)
        screen = items.isEmpty ? .overview : .results
    }

    private func finishScan(background: Bool) {
        for c in ScanEngine.displayOrder where categoryStatus[c] != .done { categoryStatus[c] = .done }
        scanning = false
        scanDuration = Date().timeIntervalSince(scanStarted ?? Date())
        lastScan = Date()
        Prefs.lastScan = lastScan
        if background { Notifier.post("Sweep found \(Fmt.gb(foundTotal))", "Open Sweep to review what can be cleaned.") }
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

    func quickClean() {
        guard cleaning?.phase != .cleaning, cleaning?.phase != .preparing, !quickPresets.isEmpty else { return }
        if Demo.enabled { Demo.playCleaning(in: self); return }
        let presets = quickPresets
        let run = CleaningRun(phase: .preparing, items: [], mode: deleteMode,
                              scope: "Quick Clean · " + Preset.allCases.filter(presets.contains).map(\.title).joined(separator: ", "),
                              freeBefore: Disk.info().free)
        cleaning = run
        screen = .cleaning
        NSApp.activate(ignoringOtherApps: true)
        Task {
            let found = await ScanEngine.run(settings: Prefs.scanSettings(), onlyPresets: presets,
                                             onPath: { p in run.current = p }, onCategoryStart: { _ in }, onItems: { _, _, _ in })
            run.items = found.sorted { $0.size > $1.size }
            run.statuses = found.map { _ in .pending }
            run.phase = .cleaning
            await execute(run, quitApps: Prefs.quitAppsWithoutAsking)
        }
    }

    private func execute(_ run: CleaningRun, quitApps: Bool) async {
        run.started = Date()
        for (i, item) in run.items.enumerated() {
            run.statuses[i] = .running
            run.current = item.title
            let outcome = await Cleaner.clean(item, mode: run.mode, quitApps: quitApps)
            if outcome.ok {
                run.statuses[i] = outcome.error.map { .partial($0) } ?? .ok
                run.cleaned += item.size
            } else {
                run.statuses[i] = .failed(outcome.error ?? "Failed")
            }
        }
        run.phase = .done
        run.finished = Date()
        refreshDisk()
        run.freeAfter = disk.free
        let cleanedIDs = Set(run.items.enumerated().filter {
            if case .failed = run.statuses[$0.offset] { return false } else { return true }
        }.map(\.element.id))
        items.removeAll { cleanedIDs.contains($0.id) }
        selection.subtract(cleanedIDs)

        let lines = run.items.enumerated().map { i, item -> HistoryEntry.Line in
            var ok = true, err: String?
            switch run.statuses[i] {
            case .failed(let e): ok = false; err = e
            case .partial(let e): err = e
            default: break
            }
            return HistoryEntry.Line(title: item.title, category: item.category, size: item.size, ok: ok, error: err)
        }
        if !lines.isEmpty {
            history.insert(HistoryEntry(date: Date(), scope: run.scope, mode: run.mode, freeBefore: run.freeBefore,
                                        freeAfter: run.freeAfter, lines: lines), at: 0)
            if !Demo.enabled { HistoryStore.save(history) }
        }
        if !NSApp.isActive { Notifier.post("Cleaned \(Fmt.gb(run.cleaned))", "\(Fmt.gb(run.freeAfter)) free now.") }
    }

    func emptyTrash() {
        Task {
            _ = await Cleaner.emptyTrash()
            refreshDisk()
            refreshTrashSize()
            cleaning?.freeAfter = disk.free
        }
    }

    // MARK: Quick Clean estimate

    /// Sizes per preset from a light background scan, so Quick Clean shows numbers before any full scan.
    var presetEstimates: [Preset: Int64] = [:]
    /// Size of ~/.Trash, only measured with Full Disk Access (reading it otherwise fails).
    var trashSize: Int64?

    func refreshTrashSize() {
        guard Disk.hasFullDiskAccess else { trashSize = nil; return }
        Task.detached(priority: .utility) {
            let size = await FS.size(FS.home + "/.Trash", timeout: 30)
            await MainActor.run { self.trashSize = size }
        }
    }
    var estimating = false

    func estimatePresets() {
        guard !estimating else { return }
        estimating = true
        Task {
            let found = await ScanEngine.run(settings: Prefs.scanSettings(), onlyPresets: Set(Preset.allCases),
                                             onPath: { _ in }, onCategoryStart: { _ in }, onItems: { _, _, _ in })
            var sums: [Preset: Int64] = [:]
            for i in found { if let p = i.preset { sums[p, default: 0] += i.size } }
            presetEstimates = sums
            estimating = false
        }
    }

    func presetSize(_ p: Preset) -> Int64? {
        if !items.isEmpty && !scanning {
            return items.filter { $0.preset == p && $0.risk == .safe && !$0.isBlocked }.reduce(0) { $0 + $1.size }
        }
        return estimating && presetEstimates.isEmpty ? nil : (presetEstimates[p] ?? 0)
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
