import AppKit
import Foundation

/// The weekly Quick Clean: runs the Quick Clean presets on the day and time the user picked,
/// or a few minutes after the Mac wakes if it slept through that time. Never twice in a week,
/// never quits an app, and only takes safe items a scan would select by itself.
extension AppState {
    /// The next run, after a skipped one if the user skipped it.
    var nextAutoClean: Date? {
        guard autoClean else { return nil }
        let next = schedule.next(after: Date())
        return isSkipped(next) ? schedule.next(after: next) : next
    }

    var nextAutoCleanSkipped: Bool {
        autoClean && isSkipped(schedule.next(after: Date()))
    }

    func toggleSkipNextAutoClean() {
        let next = schedule.next(after: Date())
        autoCleanSkip = isSkipped(next) ? nil : next
        scheduleAutoClean()
    }

    private func isSkipped(_ slot: Date) -> Bool {
        autoCleanSkip.map { abs($0.timeIntervalSince(slot)) < 1 } ?? false
    }

    func scheduleChanged() {
        Prefs.autoCleanSince = Date()
        autoCleanSkip = nil
        scheduleAutoClean()
    }

    /// A timer for the next run. Timers stop counting while the Mac sleeps, so waking up and
    /// the ten-minute tick check again.
    func scheduleAutoClean(retryIn seconds: TimeInterval? = nil) {
        autoTimer?.invalidate()
        autoTimer = nil
        guard autoClean else { return }
        let fire = seconds.map { Date().addingTimeInterval($0) } ?? schedule.next(after: Date()).addingTimeInterval(2)
        let t = Timer(fire: fire, interval: 0, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.checkAutoClean()
                if self?.autoTimer?.isValid != true { self?.scheduleAutoClean() }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        autoTimer = t
    }

    /// The run that is due now, if any: the last scheduled time has passed, it wasn't skipped,
    /// the schedule existed then, and nothing ran in the last six days.
    private func dueAutoClean(now: Date = Date()) -> Date? {
        guard autoClean, !Demo.enabled else { return nil }
        let slot = schedule.previous(atOrBefore: now)
        guard slot > (Prefs.autoCleanSince ?? now), !isSkipped(slot) else { return nil }
        if let last = Prefs.autoCleanLast, last >= slot || now.timeIntervalSince(last) < 6 * 86400 { return nil }
        return slot
    }

    func checkAutoClean() {
        if let skip = autoCleanSkip, skip < Date().addingTimeInterval(-86400) { autoCleanSkip = nil }
        guard dueAutoClean() != nil else { return }
        let busy = scanning || updater.isInstalling || (cleaning.map { $0.phase != .done } ?? false)
        if busy {
            scheduleAutoClean(retryIn: 300)
            return
        }
        Prefs.autoCleanLast = Date()
        runAutoClean()
        scheduleAutoClean()
    }

    private func runAutoClean() {
        let presets = quickPresets
        guard !presets.isEmpty else { return }
        let run = CleaningRun(phase: .preparing, items: [], mode: deleteMode,
                              scope: "Weekly Quick Clean · " + Preset.allCases.filter(presets.contains).map(\.title).joined(separator: ", "),
                              freeBefore: Disk.info().free)
        run.origin = .schedule
        run.presets = Preset.allCases.filter(presets.contains)
        cleaning = run
        lastAutoRun = run
        Task {
            let found = await ScanEngine.run(settings: Prefs.scanSettings(), onlyPresets: presets,
                                             onPath: { p in run.current = p }, onCategoryStart: { _ in }, onItems: { _, _, _ in })
            // Emptying the user's own Trash is never automatic.
            run.items = found.filter(Self.quickCleanTakes).sorted { $0.size > $1.size }
            run.statuses = run.items.map { _ in .pending }
            run.phase = .cleaning
            await execute(run, quitApps: false)
        }
    }

    /// What Quick Clean takes, on schedule or from the menu bar: Safe items a scan would pick by
    /// itself. Emptying the user's own Trash is never part of it.
    nonisolated static func quickCleanTakes(_ item: CleanupItem) -> Bool {
        quickCleanCould(item) && !item.isSkipped
    }

    /// What Quick Clean would take if nothing were unticked. Its page lists these under each preset.
    nonisolated static func quickCleanCould(_ item: CleanupItem) -> Bool {
        item.risk == .safe && item.autoSelect && !item.isBlocked && !touchesTrash(item)
    }

    /// The notification after a weekly Quick Clean, or after one from the menu bar that ended
    /// with the panel closed.
    func notifyQuickClean(_ run: CleaningRun) {
        let weekly = run.origin == .schedule
        let name = weekly ? "Weekly Quick Clean" : "Quick Clean"
        let kind = weekly ? "weekly" : "quick"
        let skipped = run.skippedForApps
        guard run.cleaned > 0 || !skipped.isEmpty else { return }
        var skippedText: String?
        if skipped.count == 1 {
            skippedText = "\(skipped[0].app) was open, so \(skipped[0].item) stayed." + (weekly ? " It goes next week." : "")
        } else if skipped.count > 1 {
            skippedText = "\(skipped.count) items stayed because their apps were open." + (weekly ? " They go next week." : "")
        }
        let show = Notifier.Action(id: "show", title: "Show in Sweep", opensApp: true)
        if run.waitingInTrash {
            Notifier.post("\(name): \(Fmt.gb(run.cleaned))",
                          skippedText ?? "Moved to the Trash: \(Self.cleanedList(run)). Free the space from here.",
                          kind: kind,
                          actions: [Notifier.Action(id: "free", title: "Free \(Fmt.gb(run.trashedBytes))"), show])
        } else {
            let next = weekly ? nextAutoClean.map { " Next run: \(Fmt.slot($0))." } ?? "" : ""
            Notifier.post(run.cleaned > 0 ? "\(name) freed \(Fmt.gb(run.cleaned))" : "\(name) waited",
                          skippedText ?? "\(Fmt.gb(run.freeAfter)) free now.\(next)",
                          kind: kind, actions: [show])
        }
    }

    nonisolated private static func touchesTrash(_ item: CleanupItem) -> Bool {
        let trash = FS.home + "/.Trash"
        switch item.action {
        case .paths(let p), .contents(let p): return p.contains { $0 == trash || $0.hasPrefix(trash + "/") }
        case .commands: return false
        }
    }

    /// "DerivedData, build folders and tool caches".
    private static func cleanedList(_ run: CleaningRun) -> String {
        let done = run.items.enumerated().filter {
            switch run.statuses[$0.offset] {
            case .ok, .partial: return true
            default: return false
            }
        }.compactMap(\.element.preset)
        let names = Preset.allCases.filter(Set(done).contains).map(\.shortName)
        guard let last = names.last else { return "caches" }
        return names.count == 1 ? last : names.dropLast().joined(separator: ", ") + " and " + last
    }

    func notificationClicked(_ kind: String, _ action: String) {
        switch (kind, action) {
        case ("weekly", "free"):
            if let run = lastAutoRun { freeTrashed(run) }
        case ("quick", "free"):
            if let run = lastQuickRun ?? cleaning, run.origin == .quick { freeTrashed(run) }
        case ("quick", _):
            openMain(.quickClean)
        case ("weekly", _):
            openMain(.history)
        case ("scan", _):
            openMain(.results)
        default:
            openMain(nil)
        }
    }
}

extension Preset {
    /// How a notification names it.
    var shortName: String {
        switch self {
        case .toolCaches: "tool caches"
        case .buildFolders: "build folders"
        case .derivedData: "DerivedData"
        case .appCaches: "app caches"
        case .containerCache: "container build cache"
        case .deadSimulators: "dead simulators"
        case .runnerLeftovers: "old runner versions"
        case .logsTrash: "logs"
        }
    }
}
