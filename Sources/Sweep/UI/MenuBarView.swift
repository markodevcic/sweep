import SwiftUI

/// The menu bar panel: disk, updates and the next weekly Quick Clean at a glance. Quick Clean,
/// its presets, Smart Scan and cleaning all run here; only the ↗ buttons open the window.
struct MenuBarView: View {
    @Environment(AppState.self) private var state

    enum Mode: Equatable { case home, handoff, quit, presets, scanning, found, confirm, cleaning, auto, quick, cleaned, quickDone }

    private var mode: Mode {
        if state.menuPanel == .quit { return .quit }
        if let run = state.cleaning, run.origin != .app {
            if run.phase != .done { return run.origin == .schedule ? .auto : run.origin == .quick ? .quick : .cleaning }
            if state.menuPanel == .result {
                if run.origin == .menu { return .cleaned }
                if run.origin == .quick { return .quickDone }
            }
        }
        switch state.menuPanel {
        case .handoff: return .handoff
        case .presets: return .presets
        case .scan: return state.scanning ? .scanning : .found
        case .confirmClean: return state.scanning ? .scanning : .confirm
        default: return .home
        }
    }

    var body: some View {
        let mode = self.mode
        VStack(alignment: .leading, spacing: 12) {
            header(mode)
            Group {
                switch mode {
                // One branch for all three, so the disk card stays put and only the bottom changes.
                case .home, .handoff, .quit: home(mode)
                case .presets: MenuPresetsPanel()
                case .scanning: MenuScanPanel()
                case .found, .confirm: MenuFoundPanel(confirming: mode == .confirm)
                case .cleaning, .auto, .quick:
                    if let run = state.cleaning { MenuRunPanel(run: run) }
                case .cleaned, .quickDone:
                    if let run = state.cleaning { MenuCleanedPanel(run: run) }
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .transition(.opacity)
        }
        .padding(16)
        .frame(width: 360, height: 540, alignment: .top)
        .background(LinearGradient(colors: [Color(hex: 0x18162C, alpha: 0.97), Color(hex: 0x0C0D13, alpha: 0.98)],
                                   startPoint: .top, endPoint: .bottom))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color(hex: 0x2A2F45)))
        .foregroundStyle(Theme.text)
        .focusEffectDisabled()
        .preferredColorScheme(.dark)
        .animation(.easeOut(duration: 0.2), value: mode)
    }

    // MARK: Header

    private func header(_ mode: Mode) -> some View {
        HStack(spacing: 8) {
            LogoMark(size: 20)
            Text("Sweep").font(Theme.display(15, .bold))
            Spacer()
            OpenSweepPill { state.openMain(nil) }
            HeaderButton(symbol: "power", help: "Quit Sweep", danger: mode == .quit) {
                state.menuPanel = mode == .quit ? .home : .quit
            }
        }
    }

    // MARK: Home

    private func home(_ mode: Mode) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if mode == .handoff { handoff }
            MenuDiskCard()
            if mode != .quit { updateArea }
            if mode != .handoff { MenuFacts() }
            Spacer(minLength: 0)
            if mode == .quit { quitCard } else { actions(hint: !updateShown) }
        }
    }

    private var handoff: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                SymbolBox(symbol: "menubar.arrow.up.rectangle", color: Theme.mint)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sweep is still running").font(Theme.ui(13, .semibold))
                    Text(state.autoClean
                         ? "⌘Q closed the window. Sweep keeps watching your disk from here and runs the weekly Quick Clean."
                         : "⌘Q closed the window. Sweep keeps watching your disk from here.")
                        .font(Theme.ui(11.5)).foregroundStyle(Color(hex: 0xA3A8BC)).lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 6) {
                SmallGradientButton(title: "Got it") { state.menuPanel = .home }
                Button { state.menuPanel = .quit } label: {
                    Text("Quit completely").font(Theme.ui(12, .medium)).foregroundStyle(Color(hex: 0xA3A8BC))
                        .padding(.horizontal, 8).frame(height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.leading, 40)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(LinearGradient(
            colors: [Theme.mint.opacity(0.12), Theme.violet.opacity(0.10)], startPoint: .topLeading, endPoint: .bottomTrailing)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.mint.opacity(0.32)))
    }

    @ViewBuilder private var updateArea: some View {
        let u = state.updater
        if u.isInstalling {
            MenuInstallBanner()
        } else if case .failed(let message) = u.phase {
            MenuUpdateFailed(message: message)
        } else if let version = u.notice {
            HStack(spacing: 10) {
                SymbolBox(symbol: "arrow.down.to.line", color: Theme.mint)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Sweep \(version) is available").font(Theme.ui(12, .semibold)).lineLimit(1)
                    Button { u.showSheet = true; state.openMain(nil) } label: {
                        Text("See what's new").font(Theme.ui(11)).foregroundStyle(Color(hex: 0xA3A8BC))
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
                SmallGradientButton(title: "Update", height: 26) { u.install() }
            }
            .padding(9)
            .background(RoundedRectangle(cornerRadius: 12).fill(LinearGradient(
                colors: [Theme.mint.opacity(0.12), Theme.violet.opacity(0.10)], startPoint: .leading, endPoint: .trailing)))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.mint.opacity(0.3)))
        }
    }

    /// Something about an update shows above the facts, so the line about the buttons makes room.
    private var updateShown: Bool {
        let u = state.updater
        if u.isInstalling || u.notice != nil { return true }
        if case .failed = u.phase { return true }
        return false
    }

    /// Quick Clean, its presets and Smart Scan. All three stay in the panel.
    private func actions(hint: Bool) -> some View {
        let count = state.quickPresets.count
        return VStack(alignment: .leading, spacing: 8) {
            if hint {
                Text("Both run right here, without opening the window")
                    .font(Theme.ui(11)).foregroundStyle(Theme.muted).padding(.leading, 2)
            }
            HStack(spacing: 8) {
                if let run = state.cleaning, run.origin == .app, run.phase != .done {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(run.phase == .preparing ? "Finding items…" : "Cleaning · \(Fmt.gb(run.cleaned)) of \(Fmt.gb(run.total))")
                            .font(Theme.ui(12, .semibold))
                        ProgressView(value: run.progress).tint(Theme.mint)
                    }
                    .frame(height: 44)
                } else {
                    QuickCleanButton(
                        title: "Quick Clean · " + (count == 0 ? Fmt.gb(0) : state.quickEstimate.map(Fmt.gb) ?? "…"),
                        subtitle: count == 0 ? "Pick presets first"
                            : "\(count) preset\(count == 1 ? "" : "s") · " + (state.deleteMode == .trash ? "to the Trash" : "deleted for good")
                    ) { state.quickCleanInMenu() }
                    .disabled(state.cleaning.map { $0.phase != .done } ?? false)
                    .help(count == 0 ? "Pick what Quick Clean takes" : "Takes the Safe items your presets hold, right here")
                }
                PresetsButton { state.menuPanel = .presets }
            }
            SmartScanButton(scanning: state.scanning) { state.startMenuScan() }
        }
    }

    // MARK: Quit

    private var quitCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Quit Sweep completely?").font(Theme.ui(14, .semibold))
            Text(state.autoClean
                 ? "The menu bar icon goes away and the weekly Quick Clean won't run until you open Sweep again."
                 : "The menu bar icon goes away until you open Sweep again.")
                .font(Theme.ui(11.5)).foregroundStyle(Color(hex: 0xA3A8BC)).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Spacer()
                GhostButton(title: "Keep running", height: 34, padding: 14, radius: 9) { state.menuPanel = .home }
                Button {
                    QuitGate.allowed = true
                    NSApp.terminate(nil)
                } label: {
                    Text("Quit Sweep").font(Theme.ui(12, .semibold)).foregroundStyle(Theme.bg)
                        .padding(.horizontal, 14).frame(height: 34)
                        .background(RoundedRectangle(cornerRadius: 9).fill(Color(hex: 0xFF8A96)))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x1A1622)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(hex: 0xFF8A96, alpha: 0.35)))
    }
}

// MARK: - Disk and facts

private struct MenuDiskCard: View {
    @Environment(AppState.self) private var state
    var pill: String? = nil

    var body: some View {
        let d = state.disk
        let low = d.free < Int64(Prefs.lowDiskGB) * 1_000_000_000
        let (text, color): (String, Color) = pill.map { ($0, Theme.mint) } ?? (low ? ("Low on space", Theme.coral)
            : d.usedFraction > 0.9 ? ("Almost full", Theme.amber) : ("All good", Theme.mint))
        return HStack(spacing: 16) {
            MiniRing(usedFraction: d.usedFraction, hot: low || d.usedFraction > 0.9)
                .frame(width: 104, height: 104)
            VStack(alignment: .leading, spacing: 4) {
                Text(Fmt.gb(d.free)).font(Theme.number(28)).tracking(-0.5).contentTransition(.numericText())
                Text("free of \(Fmt.gb(d.total))").font(Theme.ui(12)).foregroundStyle(Color(hex: 0xA3A8BC))
                Text(text).font(Theme.ui(10, .semibold))
                    .foregroundStyle(color == Theme.mint ? Theme.riskColor(.safe) : color)
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(Capsule().fill(color.opacity(0.13)))
                    .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.border))
        .animation(.easeOut(duration: 0.6), value: d.free)
    }
}

private struct MenuFacts: View {
    @Environment(AppState.self) private var state

    var body: some View {
        let last = state.history.first
        VStack(spacing: 0) {
            fact("Last cleanup", last.map { "\(Fmt.ago($0.date)) · \(Fmt.gb($0.cleaned))" } ?? "Never")
            trash
            TimelineView(.periodic(from: .now, by: 60)) { _ in nextClean }
        }
    }

    /// Its size, or without Full Disk Access how many items it holds, and the way to empty it.
    private var trash: some View {
        let t = state.trash
        return fact("Trash", t.count == 0 ? "Empty" : t.size.map(Fmt.gb) ?? Fmt.items(t.count)) {
            if t.count > 0 {
                Button { state.emptyTrash() } label: {
                    Text(state.fullDiskAccess ? "Empty…" : "Open").font(Theme.ui(11)).underline().foregroundStyle(Color(hex: 0xA3A8BC))
                }
                .buttonStyle(.plain)
                .help(state.fullDiskAccess ? "Delete everything in the Trash for good" : "Open the Trash in Finder to empty it")
            }
        }
    }

    private func fact(_ label: String, _ value: String, @ViewBuilder action: () -> some View = { EmptyView() }) -> some View {
        HStack {
            Text(label).foregroundStyle(Color(hex: 0xA3A8BC))
            Spacer()
            Text(value).fontWeight(.semibold)
            action()
        }
        .font(Theme.ui(12))
        .padding(.horizontal, 4).padding(.vertical, 8)
        .overlay(alignment: .bottom) { Rectangle().fill(Color(hex: 0x1F2334)).frame(height: 1) }
    }

    private var nextClean: some View {
        let count = state.quickPresets.count
        return HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 1) {
                Text(state.autoClean ? "Next Quick Clean" : "Weekly Quick Clean").font(Theme.ui(12)).foregroundStyle(Color(hex: 0xA3A8BC))
                Text(!state.autoClean ? "Off" : count == 0 ? "No presets picked" : "Weekly · \(count) preset\(count == 1 ? "" : "s")")
                    .font(Theme.ui(11)).foregroundStyle(state.autoClean && count == 0 ? Theme.amber : Theme.muted)
            }
            Spacer()
            if let next = state.nextAutoClean {
                VStack(alignment: .trailing, spacing: 1) {
                    Text(Fmt.slot(next)).font(Theme.ui(12, .semibold))
                    HStack(spacing: 6) {
                        Text(Fmt.until(next)).font(Theme.ui(11)).foregroundStyle(Theme.riskColor(.safe))
                        Button { state.toggleSkipNextAutoClean() } label: {
                            Text(state.nextAutoCleanSkipped ? "Undo skip" : "Skip this one")
                                .font(Theme.ui(11)).underline().foregroundStyle(Color(hex: 0xA3A8BC))
                        }
                        .buttonStyle(.plain)
                        .help(state.nextAutoCleanSkipped ? "Run on the day you set after all" : "Leave out the next run only")
                    }
                }
            } else {
                Button { state.menuPanel = .presets } label: {
                    Text("Set up").font(Theme.ui(12, .semibold)).foregroundStyle(Theme.mint)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 4).padding(.vertical, 7)
    }
}

// MARK: - Updates

private struct MenuInstallBanner: View {
    @Environment(AppState.self) private var state

    var body: some View {
        let u = state.updater
        let version = u.release?.version ?? ""
        let (label, detail): (String, String) = switch u.phase {
        case .downloading: ("Downloading Sweep \(version)", u.expected > 0 ? "\(mb(u.received)) of \(mb(u.expected))" : mb(u.received))
        case .verifying: ("Checking the signature", "Release certificate " + String((Updater.certificate ?? "").prefix(8)).uppercased())
        case .installing: ("Installing Sweep \(version)", "")
        default: ("Restarting Sweep", "")
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(label).font(Theme.ui(12, .semibold)).lineLimit(1)
                Spacer(minLength: 0)
                Text(detail).font(Theme.ui(12)).foregroundStyle(Color(hex: 0xA3A8BC)).monospacedDigit().lineLimit(1)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(hex: 0x1E2231))
                    Capsule().fill(Theme.accent).frame(width: g.size.width * (u.phase == .downloading ? u.progress : 1))
                }
            }
            .frame(height: 5)
            .animation(.easeOut(duration: 0.2), value: u.received)
            Text("Sweep restarts by itself when it's done.").font(Theme.ui(11)).foregroundStyle(Color(hex: 0xA3A8BC))
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 12).fill(LinearGradient(
            colors: [Theme.mint.opacity(0.12), Theme.violet.opacity(0.10)], startPoint: .leading, endPoint: .trailing)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.mint.opacity(0.3)))
    }

    private func mb(_ b: Int64) -> String { String(format: "%.1f MB", Double(b) / 1_000_000) }
}

private struct MenuUpdateFailed: View {
    @Environment(AppState.self) private var state
    var message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(hex: 0xFF8A96))
                Text("Sweep didn't update").font(Theme.ui(12, .semibold))
            }
            Text(message).font(Theme.ui(11)).foregroundStyle(Color(hex: 0xA3A8BC)).lineSpacing(1.5)
                .lineLimit(4).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                SmallGradientButton(title: "Try again", height: 26) { state.updater.install() }
                GhostButton(title: "Later", height: 26, padding: 10, radius: 7) { state.updater.later() }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x1A1622)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(hex: 0xFF8A96, alpha: 0.35)))
    }
}

// MARK: - Smart Scan

private struct MenuScanPanel: View {
    @Environment(AppState.self) private var state

    var body: some View {
        let order = ScanEngine.displayOrder
        let done = order.filter { state.categoryStatus[$0] == .done }.count
        let at = order.firstIndex { state.categoryStatus[$0] != .done } ?? order.count
        let from = max(0, min(at - 3, order.count - 6))
        let rows = order[from..<min(from + 6, order.count)].map { c -> MenuRow in
            let status = state.categoryStatus[c] ?? .queued
            let found = state.categoryFound[c] ?? 0
            return MenuRow(id: c.rawValue, name: c.title,
                           state: status == .done ? .done : status == .running ? .running : .queued,
                           size: status == .done ? (found > 0 ? Fmt.gb(found) : "Nothing") : status == .running ? "…" : "",
                           dimSize: status == .done && found == 0)
        }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Smart Scan").font(Theme.display(15, .bold))
                Spacer()
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text("\(elapsed(ctx.date)) · \(done) of \(order.count)")
                        .font(Theme.ui(11.5)).foregroundStyle(Color(hex: 0xA3A8BC)).monospacedDigit()
                }
            }
            ProgressCard(progress: Double(done) / Double(max(1, order.count)), label: "Found so far",
                         value: state.foundTotal, detail: FS.pretty(state.currentPath))
            RowsCard(rows: rows)
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                OutlineButton(title: "Stop scan") {
                    state.stopScan()
                    state.menuPanel = .home
                }
                OutlineButton(title: "Open in Sweep", trailing: "arrow.up.right") { state.openMain(.scan) }
            }
            Text("Close this anytime. Sweep tells you when it's done.")
                .font(Theme.ui(11)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity)
        }
    }

    private func elapsed(_ now: Date) -> String {
        let s = Int(now.timeIntervalSince(state.scanStarted ?? now))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

private struct MenuFoundPanel: View {
    @Environment(AppState.self) private var state
    var confirming: Bool

    var body: some View {
        let total = state.foundTotal
        let safe = state.menuSafeItems
        let safeTotal = safe.reduce(0) { $0 + $1.size }
        let count = state.items.filter { !$0.isBlocked }.count
        let categories = state.categoriesWithItems.count
        let detail = "\(count) item\(count == 1 ? "" : "s") in \(categories) categor\(categories == 1 ? "y" : "ies")"
            + (state.scanDuration.map { " · " + Fmt.duration($0) } ?? "")
        return VStack(alignment: .leading, spacing: 12) {
            ResultCard(title: total > 0 ? "\(Fmt.gb(total)) found" : "Nothing to clean",
                       subtitle: total > 0 ? (state.scanStopped ? "Stopped · " : "") + detail
                                           : "Sweep found nothing worth removing.") { state.menuPanel = .home }
            if total > 0 { riskCard(total) }
            if !confirming && safeTotal > 0 {
                Notice(symbol: "checkmark.shield", color: Theme.mint,
                       text: "Clean now takes only Safe items. Review and Caution wait until you look at them in Sweep.")
            }
            Spacer(minLength: 0)
            if confirming {
                confirm(safe.count, safeTotal)
            } else {
                VStack(spacing: 8) {
                    if safeTotal > 0 {
                        PrimaryButton(title: "Clean safe items · \(Fmt.gb(safeTotal))", symbol: "bolt") { state.menuPanel = .confirmClean }
                            .disabled(state.cleaning.map { $0.phase != .done } ?? false)
                    }
                    if total > 0 {
                        OutlineButton(title: "Open results in Sweep", trailing: "arrow.up.right") { state.openMain(.results) }
                    } else {
                        OutlineButton(title: "Done") { state.menuPanel = .home }
                    }
                }
            }
        }
    }

    /// How what was found splits by risk.
    private func riskCard(_ total: Int64) -> some View {
        let parts: [(Risk, String)] = [(.safe, "rebuilt automatically"), (.review, "may hold your setup"), (.caution, "can't be restored")]
        let sizes = parts.map { state.found(risk: $0.0) }
        return VStack(alignment: .leading, spacing: 12) {
            GeometryReader { g in
                HStack(spacing: 2) {
                    ForEach(Array(parts.enumerated()), id: \.offset) { i, p in
                        if sizes[i] > 0 {
                            Rectangle().fill(color(p.0))
                                .frame(width: max(3, (g.size.width - 4) * Double(sizes[i]) / Double(max(1, total))))
                        }
                    }
                }
            }
            .frame(height: 8)
            .clipShape(Capsule())
            VStack(spacing: 6) {
                ForEach(Array(parts.enumerated()), id: \.offset) { i, p in
                    HStack(spacing: 8) {
                        Circle().fill(color(p.0)).frame(width: 7, height: 7)
                        Text(p.0.label).font(Theme.ui(12, .semibold))
                        Text(p.1).font(Theme.ui(12)).foregroundStyle(Theme.muted)
                        Spacer()
                        Text(Fmt.gb(sizes[i])).font(Theme.ui(12, .semibold)).monospacedDigit()
                    }
                    .help(p.0.explanation)
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.border))
    }

    private func color(_ r: Risk) -> Color {
        switch r {
        case .safe: Theme.mint
        case .review: Theme.amber
        case .caution: Color(hex: 0xFF8A96)
        }
    }

    private func confirm(_ count: Int, _ size: Int64) -> some View {
        let trash = state.deleteMode == .trash
        return VStack(alignment: .leading, spacing: 10) {
            Text(trash ? "Move \(Fmt.gb(size)) to the Trash?" : "Delete \(Fmt.gb(size)) for good?").font(Theme.ui(14, .semibold))
            Text("\(count) Safe item\(count == 1 ? "" : "s"): caches and build output your tools rebuild on their own. "
                 + (trash ? "You can put them back from the Trash." : "They can't be put back."))
                .font(Theme.ui(11.5)).foregroundStyle(Color(hex: 0xA3A8BC)).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Spacer()
                GhostButton(title: "Cancel", height: 34, padding: 14, radius: 9) { state.menuPanel = .scan }
                SmallGradientButton(title: trash ? "Move to Trash" : "Delete", height: 34, padding: 14, radius: 9) {
                    state.cleanSafeFromMenu()
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x171B28)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(hex: 0x2E3350)))
    }
}

// MARK: - Cleaning

private struct MenuRunPanel: View {
    @Environment(AppState.self) private var state
    var run: CleaningRun

    var body: some View {
        let scheduled = run.origin == .schedule
        let quick = run.origin == .quick
        let finding = quick && run.phase == .preparing
        let trash = run.mode == .trash
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(scheduled ? "Weekly Quick Clean" : quick ? "Quick Clean" : "Cleaning").font(Theme.display(15, .bold))
                Spacer()
                Text(finding ? "Finding items · \(run.presetsDone) of \(run.presets.count) preset\(run.presets.count == 1 ? "" : "s")"
                     : run.phase == .preparing ? "Finding items…" : "\(Fmt.gb(run.cleaned)) of \(Fmt.gb(run.total))")
                    .font(Theme.ui(11.5)).foregroundStyle(Color(hex: 0xA3A8BC)).monospacedDigit()
            }
            if finding {
                ProgressCard(progress: Double(run.presetsDone) / Double(max(1, run.presets.count)), label: "Found so far",
                             value: run.presetFound.values.reduce(0, +), detail: FS.pretty(run.current))
                RowsCard(rows: presetRows)
            } else {
                ProgressCard(progress: run.progress, label: trash ? "Moved to the Trash" : "Deleted",
                             value: run.cleaned, detail: run.phase == .preparing ? FS.pretty(run.current) : run.current)
                if !itemRows.isEmpty { RowsCard(rows: itemRows) }
            }
            Spacer(minLength: 0)
            if scheduled || quick {
                HStack(spacing: 8) {
                    OutlineButton(title: run.stopRequested ? "Stopping…" : "Stop") { run.stopRequested = true }
                        .disabled(run.stopRequested)
                    OutlineButton(title: "Open in Sweep", trailing: "arrow.up.right") { state.openMain(quick ? .quickClean : .cleaning) }
                }
                Text(scheduled
                     ? "Started on schedule, \(WeeklySchedule.dayName(state.schedule.weekday)) \(WeeklySchedule.timeLabel(state.schedule.minutes)) · only your Quick Clean presets"
                     : trash ? "Close this anytime. It all goes to the Trash first." : "Close this anytime. Your tools rebuild these when needed.")
                    .font(Theme.ui(11)).foregroundStyle(Theme.muted).multilineTextAlignment(.center).frame(maxWidth: .infinity)
            } else {
                OutlineButton(title: "Open in Sweep", trailing: "arrow.up.right") { state.openMain(.cleaning) }
                Text(trash ? "Everything goes to the Trash, so you can put it back." : "Deleted for good. Your tools rebuild these when needed.")
                    .font(Theme.ui(11)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity)
            }
        }
    }

    /// While Quick Clean looks: one row per preset, with what it holds once it's done.
    private var presetRows: [MenuRow] {
        run.presets.enumerated().map { i, p in
            let found = run.presetFound[p] ?? 0
            if i < run.presetsDone {
                return MenuRow(id: p.rawValue, name: p.title, state: .done, size: found > 0 ? Fmt.gb(found) : "Nothing", dimSize: found == 0)
            }
            return MenuRow(id: p.rawValue, name: p.title, state: i == run.presetsDone ? .running : .queued, size: i == run.presetsDone ? "…" : "")
        }
    }

    private var itemRows: [MenuRow] {
        let at = run.statuses.firstIndex { $0 == .running || $0 == .pending } ?? run.items.count
        let from = max(0, min(at - 3, run.items.count - 6))
        return run.items.indices.dropFirst(from).prefix(6).map { i -> MenuRow in
            let item = run.items[i]
            switch run.statuses[i] {
            case .ok, .partial: return MenuRow(id: item.id, name: item.title, state: .done, size: Fmt.gb(item.size))
            case .running: return MenuRow(id: item.id, name: item.title, state: .running, size: "…")
            case .pending: return MenuRow(id: item.id, name: item.title, state: .queued, size: "")
            case .failed(let e): return MenuRow(id: item.id, name: item.title, state: .skipped, size: "Skipped", dimSize: true, help: e)
            }
        }
    }
}

private struct MenuCleanedPanel: View {
    @Environment(AppState.self) private var state
    var run: CleaningRun

    var body: some View {
        let quick = run.origin == .quick
        let waiting = run.waitingInTrash
        let duration = Fmt.duration((run.finished ?? Date()).timeIntervalSince(run.started))
        let skipped = run.skippedSuffix
        let remaining = state.foundTotal
        let risky = state.found(risk: .review) + state.found(risk: .caution)
        let nothing = run.cleaned == 0 && run.okCount == 0
        return VStack(alignment: .leading, spacing: 12) {
            if !waiting && !nothing { MenuDiskCard(pill: run.cleaned > 0 ? "+\(Fmt.gb(run.cleaned)) freed" : nil) }
            // "Nothing to clean" only when there was nothing; skipped items get "Nothing cleaned" and why.
            ResultCard(title: nothing ? (quick && run.failedCount == 0 ? "Nothing to clean" : "Nothing cleaned")
                            : waiting ? "\(Fmt.gb(run.trashedBytes)) in the Trash" : "\(Fmt.gb(run.cleaned)) freed",
                       subtitle: nothing && run.failedCount > 0 ? run.nothingCleanedNote
                            : nothing && quick ? "Your presets hold nothing right now."
                            : (waiting ? "\(Fmt.items(run.okCount)) moved there · \(duration)" : "\(Fmt.items(run.okCount)) deleted · \(duration)") + skipped)
            if waiting {
                HStack(spacing: 10) {
                    SymbolBox(symbol: "trash", color: Color(hex: 0xA3A8BC), fill: Color(hex: 0x1C2030))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Free the space now?").font(Theme.ui(12, .semibold))
                        Text(run.okCount == 1 ? "Deletes only this item from the Trash." : "Deletes only these \(run.okCount) items from the Trash.").font(Theme.ui(11)).foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    SmallGradientButton(title: run.freeing ? "Freeing…" : "Free \(Fmt.gb(run.trashedBytes))") { state.freeTrashed(run) }
                        .disabled(run.freeing)
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.border))
                if quick { went }
            }
            if !quick && remaining > 0 {
                Notice(symbol: "exclamationmark.circle", color: Theme.amber,
                       text: remaining == risky ? "\(Fmt.gb(remaining)) of Review and Caution items waits for you to check."
                                                : "\(Fmt.gb(remaining)) more waits for you to review in Sweep.")
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                if quick {
                    OutlineButton(title: "Show in Sweep", trailing: "arrow.up.right", height: 40) { state.openMain(.quickClean) }
                } else if remaining > 0 {
                    OutlineButton(title: "Review the rest", trailing: "arrow.up.right", height: 40) { state.openMain(.results) }
                }
                SmallGradientButton(title: "Done", height: 40, fullWidth: true) {
                    // Done here also sends Quick Clean's page back to the presets.
                    if quick, state.lastQuickRun === run { state.lastQuickRun = nil }
                    state.menuPanel = .home
                }
            }
        }
    }

    /// What Quick Clean took: the biggest four, the rest in History.
    private var went: some View {
        let done = run.items.indices.filter {
            switch run.statuses[$0] {
            case .ok, .partial: return true
            default: return false
            }
        }.map { run.items[$0] }
        return VStack(alignment: .leading, spacing: 0) {
            Text("What went").font(Theme.ui(11)).foregroundStyle(Theme.muted).padding(.top, 2).padding(.bottom, 4)
            ForEach(done.prefix(4)) { item in
                HStack(spacing: 10) {
                    Text(item.title).font(Theme.ui(12)).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 6)
                    Text(Fmt.gb(item.size)).font(Theme.ui(12, .semibold)).monospacedDigit()
                }
                .frame(height: 26)
            }
            if done.count > 4 {
                Text("\(done.count - 4) more, all listed in History").font(Theme.ui(11)).foregroundStyle(Theme.muted).padding(.top, 2)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.border))
    }
}

// MARK: - Quick Clean presets

/// The presets Quick Clean takes and the weekly run, picked right in the panel.
private struct MenuPresetsPanel: View {
    @Environment(AppState.self) private var state

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Button { state.menuPanel = .home } label: {
                    Image(systemName: "chevron.left").font(.system(size: 11, weight: .bold)).foregroundStyle(Color(hex: 0xA3A8BC))
                        .frame(width: 26, height: 26)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0x1C2030)))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Back")
                Text("Quick Clean presets").font(Theme.display(15, .bold))
                Spacer()
                Text(state.quickPresets.isEmpty ? Fmt.gb(0) : state.quickEstimate.map(Fmt.gb) ?? "…")
                    .font(Theme.ui(12)).foregroundStyle(Color(hex: 0xA3A8BC)).monospacedDigit()
            }
            VStack(spacing: 0) {
                ForEach(Preset.allCases) { row($0) }
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.border))
            weekly
            Spacer(minLength: 0)
            SmallGradientButton(title: "Done", height: 40, fullWidth: true) { state.menuPanel = .home }
        }
    }

    private func row(_ p: Preset) -> some View {
        let on = state.quickPresets.contains(p)
        let size = state.presetSize(p)
        return Button {
            if on { state.quickPresets.remove(p) } else { state.quickPresets.insert(p) }
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    if on {
                        RoundedRectangle(cornerRadius: 5).fill(Theme.accentDiag)
                        Image(systemName: "checkmark").font(.system(size: 8, weight: .heavy)).foregroundStyle(Theme.bg)
                    } else {
                        RoundedRectangle(cornerRadius: 5).strokeBorder(Color(hex: 0x3A3F55), lineWidth: 1.5)
                    }
                }
                .frame(width: 16, height: 16)
                VStack(alignment: .leading, spacing: 0) {
                    Text(p.title).font(Theme.ui(12, .medium)).lineLimit(1)
                    Text(p.subtitle).font(Theme.ui(10.5)).foregroundStyle(Theme.muted).lineLimit(1)
                }
                Spacer(minLength: 6)
                Text(size.map(Fmt.gb) ?? "…").font(Theme.ui(12, .semibold)).monospacedDigit()
                    .foregroundStyle((size ?? 1) > 0 ? Theme.text : Color(hex: 0x5C6178))
            }
            .frame(height: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var weekly: some View {
        let (sub, color): (String, Color) = !state.autoClean ? ("Off · runs on click", Theme.muted)
            : state.quickPresets.isEmpty ? ("Pick a preset first", Theme.amber)
            : (state.nextAutoClean.map { "Next: " + Fmt.slot($0) } ?? "On", Theme.riskColor(.safe))
        return HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Run every week").font(Theme.ui(12.5, .semibold)).lineLimit(1)
                Text(sub).font(Theme.ui(10.5)).foregroundStyle(color).lineLimit(1)
            }
            .layoutPriority(1)
            Spacer(minLength: 4)
            MenuPill(label: String(WeeklySchedule.dayName(state.schedule.weekday).prefix(3)), help: "Day") {
                ForEach(WeeklySchedule.weekdays, id: \.self) { d in
                    Button(WeeklySchedule.dayName(d)) { state.schedule.weekday = d }
                }
            }
            Text("at").font(Theme.ui(11)).foregroundStyle(Theme.muted)
            MenuPill(label: WeeklySchedule.timeLabel(state.schedule.minutes), help: "Time") {
                ForEach(WeeklySchedule.times, id: \.self) { m in
                    Button(WeeklySchedule.timeLabel(m)) { state.schedule.minutes = m }
                }
            }
            MenuSwitch(on: state.autoClean, label: "Run every week") { state.autoClean.toggle() }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.border))
    }
}

// MARK: - Pieces

/// A finished scan or clean: a big tick, how much, and one line on what.
private struct ResultCard: View {
    var title: String
    var subtitle: String
    var onClose: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "checkmark").font(.system(size: 18, weight: .heavy)).foregroundStyle(Theme.bg)
                .frame(width: 40, height: 40).background(Circle().fill(Theme.accentDiag))
            Text(title).font(Theme.number(28)).tracking(-0.6).foregroundStyle(Theme.accent)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(subtitle).font(Theme.ui(12)).foregroundStyle(Color(hex: 0xA3A8BC))
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18).padding(.horizontal, 14)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.border))
        .overlay(alignment: .topTrailing) {
            if let onClose {
                Button(action: onClose) {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.muted)
                        .frame(width: 22, height: 22).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Back")
                .padding(6)
            }
        }
    }
}

private struct MenuRow: Identifiable {
    enum State { case done, running, queued, skipped }
    var id: String
    var name: String
    var state: State
    var size: String
    var dimSize = false
    var help: String? = nil
}

/// The ring with a percentage, a big number and the path being worked on.
private struct ProgressCard: View {
    var progress: Double
    var label: String
    var value: Int64
    var detail: String

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().inset(by: 3.5).stroke(Color(hex: 0x1E2231), lineWidth: 7)
                Circle().inset(by: 3.5).trim(from: 0, to: max(0.001, progress))
                    .stroke(Theme.accentDiag, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.3), value: progress)
                Text("\(Int((progress * 100).rounded()))%").font(Theme.number(15)).foregroundStyle(Theme.mint).monospacedDigit()
            }
            .frame(width: 76, height: 76)
            VStack(alignment: .leading, spacing: 2) {
                Text(label.uppercased()).font(Theme.ui(10.5)).tracking(1).foregroundStyle(Theme.muted)
                Text(Fmt.gb(value)).font(Theme.number(26)).tracking(-0.5).foregroundStyle(Theme.accent)
                    .contentTransition(.numericText())
                Text(detail.isEmpty ? " " : detail).font(Theme.ui(11)).foregroundStyle(Theme.muted)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.border))
    }
}

private struct RowsCard: View {
    var rows: [MenuRow]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(rows) { r in
                HStack(spacing: 9) {
                    Group {
                        switch r.state {
                        case .done: Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(Theme.mint)
                        case .running: MenuSpinner()
                        case .queued: Circle().fill(Color(hex: 0x3A3F55)).frame(width: 6, height: 6)
                        case .skipped: Image(systemName: "minus").font(.system(size: 10, weight: .heavy)).foregroundStyle(Theme.amber)
                        }
                    }
                    .frame(width: 16)
                    Text(r.name).font(Theme.ui(12)).lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(r.state == .queued ? Theme.muted : Theme.text)
                    Spacer(minLength: 6)
                    Text(r.size).font(Theme.ui(12, .semibold)).monospacedDigit()
                        .foregroundStyle(r.dimSize ? Theme.muted : Theme.text)
                }
                .frame(height: 30)
                .help(r.help ?? "")
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.border))
        .animation(.easeOut(duration: 0.2), value: rows.map(\.id))
    }
}

private struct MenuSpinner: View {
    @State private var turning = false
    var body: some View {
        Circle().trim(from: 0, to: 0.75)
            .stroke(Theme.mint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            .frame(width: 11, height: 11)
            .rotationEffect(.degrees(turning ? 360 : 0))
            .animation(.linear(duration: 0.8).repeatForever(autoreverses: false), value: turning)
            .onAppear { turning = true }
    }
}

private struct Notice: View {
    var symbol: String
    var color: Color
    var text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(color)
            Text(text).font(Theme.ui(11.5)).foregroundStyle(Color(hex: 0xC9CDDB)).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 10).fill(color.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(color.opacity(0.25)))
    }
}

private struct SymbolBox: View {
    var symbol: String
    var color: Color
    var fill: Color? = nil

    var body: some View {
        Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(color)
            .frame(width: 30, height: 30)
            .background(RoundedRectangle(cornerRadius: 8).fill(fill ?? color.opacity(0.16)))
    }
}

private struct HeaderButton: View {
    var symbol: String
    var help: String
    var danger = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium))
                .foregroundStyle(danger ? Color(hex: 0xFF8A96) : Color(hex: 0xA3A8BC))
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 7).fill(danger ? Color(hex: 0xFF8A96, alpha: 0.16) : Color(hex: 0x1C2030)))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(danger ? Color(hex: 0xFF8A96, alpha: 0.45) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

/// The one header button that opens the window, so the ↗ means "leaves the panel".
private struct OpenSweepPill: View {
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text("Open Sweep").font(Theme.ui(12, .medium))
                Image(systemName: "arrow.up.right").font(.system(size: 9, weight: .bold))
            }
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 10).frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 7).fill(hover ? Theme.cardHi : Color(hex: 0x1C2030)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help("Opens the Sweep window")
    }
}

/// Next to Quick Clean: opens the presets in the panel.
private struct PresetsButton: View {
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: "checklist").font(.system(size: 14, weight: .medium))
                Text("Presets").font(Theme.ui(10.5, .medium))
            }
            .foregroundStyle(Theme.text)
            .frame(width: 62, height: 44)
            .background(RoundedRectangle(cornerRadius: 10).fill(hover ? Theme.cardHi : Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(hex: 0x2A2F42)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help("Pick what Quick Clean takes")
    }
}

private struct SmartScanButton: View {
    var scanning: Bool
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .bold))
                VStack(alignment: .leading, spacing: 0) {
                    Text(scanning ? "Scanning…" : "Smart Scan").font(Theme.ui(13, .semibold))
                    Text("Everything, read-only · about a minute").font(Theme.ui(10)).foregroundStyle(Theme.muted).lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.muted)
            }
            .foregroundStyle(Theme.text)
            .padding(.leading, 14).padding(.trailing, 12).frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 10).fill(hover ? Theme.cardHi : Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(hex: 0x2A2F42)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help("Looks everywhere and deletes nothing")
    }
}

/// Drawn by hand: the system switch turns grey in a panel whose app isn't the active one.
private struct MenuSwitch: View {
    var on: Bool
    var label: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: on ? .trailing : .leading) {
                Capsule().fill(on ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color(hex: 0x2A2F42)))
                Circle().fill(on ? Theme.bg : Color(hex: 0x8B90A5)).frame(width: 14, height: 14).padding(3)
            }
            .frame(width: 34, height: 20)
            .animation(.easeOut(duration: 0.15), value: on)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(on ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }
}

/// A small pull-down for the weekly run's day and time.
private struct MenuPill<Items: View>: View {
    var label: String
    var help: String
    @ViewBuilder var items: Items

    var body: some View {
        Menu { items } label: {
            HStack(spacing: 4) {
                Text(label).font(Theme.ui(11.5)).monospacedDigit()
                Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold)).foregroundStyle(Theme.muted)
            }
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 8).frame(height: 24)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color(hex: 0x1C2030)))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(help)
    }
}

private struct OutlineButton: View {
    var title: String
    var symbol: String? = nil
    var trailing: String? = nil
    var height: CGFloat = 36
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.system(size: 11, weight: .bold)) }
                Text(title).font(Theme.ui(12))
                if let trailing { Image(systemName: trailing).font(.system(size: 10, weight: .bold)) }
            }
            .frame(maxWidth: .infinity).frame(height: height)
            .background(RoundedRectangle(cornerRadius: 10).fill(hover ? Theme.cardHi : .clear))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(hex: 0x2A2F42)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

private struct PrimaryButton: View {
    var title: String
    var symbol: String
    var action: () -> Void
    @State private var hover = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 15, weight: .bold))
                Text(title).font(Theme.ui(13, .bold))
                Spacer(minLength: 0)
            }
            .foregroundStyle(Theme.bg)
            .padding(.horizontal, 14).frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.accent))
            .brightness(hover ? 0.05 : 0)
            .opacity(enabled ? 1 : 0.5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

private struct SmallGradientButton: View {
    var title: String
    var height: CGFloat = 28
    var padding: CGFloat = 12
    var radius: CGFloat = 7
    var fullWidth = false
    var action: () -> Void
    @State private var hover = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            Text(title).font(Theme.ui(height > 30 ? 13 : 12, .semibold)).foregroundStyle(Theme.bg).lineLimit(1)
                .padding(.horizontal, padding).frame(height: height)
                .frame(maxWidth: fullWidth ? .infinity : nil)
                .background(RoundedRectangle(cornerRadius: radius).fill(Theme.accent))
                .brightness(hover ? 0.05 : 0)
                .opacity(enabled ? 1 : 0.6)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

/// The popover's plain usage ring: track plus a gradient arc with the percent inside.
private struct MiniRing: View {
    var usedFraction: Double
    var hot: Bool
    /// What the last ring showed. A ring built again, after a scan or a clean in the panel,
    /// starts there, so it only moves when the disk really changed.
    nonisolated(unsafe) private static var lastShown: Double?
    @State private var shown = MiniRing.lastShown ?? 0

    var body: some View {
        ZStack {
            Circle().stroke(Color(hex: 0x1E2231), lineWidth: 9).padding(8)
            Circle().trim(from: 0, to: shown)
                .stroke(LinearGradient(colors: hot ? [Theme.amber, Theme.coral] : [Theme.mint, Theme.violet],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90)).padding(8)
            VStack(spacing: 0) {
                Text("\(Int((usedFraction * 100).rounded()))%").font(Theme.number(18))
                Text("used").font(Theme.ui(10)).foregroundStyle(Theme.muted)
            }
        }
        .onAppear {
            let first = Self.lastShown == nil
            Self.lastShown = usedFraction
            guard shown != usedFraction else { return }
            withAnimation(first ? .timingCurve(0.16, 1, 0.3, 1, duration: 1.4) : .easeOut(duration: 0.6)) { shown = usedFraction }
        }
        .onChange(of: usedFraction) { _, v in
            Self.lastShown = v
            withAnimation(.easeOut(duration: 0.6)) { shown = v }
        }
    }
}

private struct QuickCleanButton: View {
    var title: String
    var subtitle: String
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "bolt").font(.system(size: 15, weight: .bold))
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(Theme.ui(13, .bold))
                    Text(subtitle).font(Theme.ui(10, .medium)).opacity(0.75).lineLimit(1).truncationMode(.tail)
                }
                Spacer(minLength: 4)
                Text("⌥⌘K").font(Theme.ui(11, .semibold)).opacity(0.7)
            }
            .foregroundStyle(Theme.bg)
            .padding(.horizontal, 14).frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 10).fill(Theme.accent))
            .brightness(hover ? 0.05 : 0)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}
