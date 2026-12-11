import SwiftUI

/// The menu bar panel: disk, updates and the next weekly Quick Clean at a glance, plus Smart Scan
/// and cleaning without opening the window.
struct MenuBarView: View {
    @Environment(AppState.self) private var state

    enum Mode: Equatable { case home, handoff, quit, scanning, found, confirm, cleaning, auto, cleaned }

    private var mode: Mode {
        if state.menuPanel == .quit { return .quit }
        if let run = state.cleaning, run.origin != .app {
            if run.phase != .done { return run.origin == .schedule ? .auto : .cleaning }
            if run.origin == .menu && state.menuPanel == .result { return .cleaned }
        }
        switch state.menuPanel {
        case .handoff: return .handoff
        case .scan: return state.scanning ? .scanning : .found
        case .confirmClean: return state.scanning ? .scanning : .confirm
        default: return .home
        }
    }

    var body: some View {
        let mode = self.mode
        VStack(alignment: .leading, spacing: 14) {
            header(mode)
            Group {
                switch mode {
                case .home, .handoff: home(mode)
                case .quit: quit
                case .scanning: MenuScanPanel()
                case .found, .confirm: MenuFoundPanel(confirming: mode == .confirm)
                case .cleaning, .auto:
                    if let run = state.cleaning { MenuRunPanel(run: run) }
                case .cleaned:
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
            HeaderButton(symbol: "slider.horizontal.3", help: "Settings") { state.openMain(.settings) }
            HeaderButton(symbol: "power", help: "Quit Sweep", danger: mode == .quit) {
                state.menuPanel = mode == .quit ? .home : .quit
            }
        }
    }

    // MARK: Home

    private func home(_ mode: Mode) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if mode == .handoff { handoff }
            MenuDiskCard()
            updateArea
            if mode != .handoff { MenuFacts() }
            Spacer(minLength: 0)
            actions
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

    @ViewBuilder private var actions: some View {
        VStack(spacing: 8) {
            if let run = state.cleaning, run.origin == .app, run.phase != .done {
                VStack(alignment: .leading, spacing: 6) {
                    Text(run.phase == .preparing ? "Finding items…" : "Cleaning · \(Fmt.gb(run.cleaned)) of \(Fmt.gb(run.total))")
                        .font(Theme.ui(12, .semibold))
                    ProgressView(value: run.progress).tint(Theme.mint)
                }
                .frame(height: 44)
            } else {
                QuickCleanButton(
                    title: "Quick Clean · " + (state.quickEstimate.map(Fmt.gb) ?? "…"),
                    subtitle: state.quickPresets.isEmpty ? "No presets selected"
                        : Preset.allCases.filter(state.quickPresets.contains).map(\.title).joined(separator: " · ")
                ) {
                    state.quickClean()
                    state.openMain(.cleaning)
                }
                .disabled(state.quickPresets.isEmpty || (state.cleaning.map { $0.phase != .done } ?? false))
                .opacity(state.quickPresets.isEmpty ? 0.5 : 1)
            }
            HStack(spacing: 8) {
                OutlineButton(title: state.scanning ? "Scanning…" : "Smart Scan", symbol: "magnifyingglass") { state.startMenuScan() }
                OutlineButton(title: "Open Sweep") { state.openMain(nil) }
            }
        }
    }

    // MARK: Quit

    private var quit: some View {
        VStack(alignment: .leading, spacing: 14) {
            MenuDiskCard()
            MenuFacts()
            Spacer(minLength: 0)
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
            fact("Trash", state.trashSize.map(Fmt.gb) ?? (state.fullDiskAccess ? "…" : "—"))
            TimelineView(.periodic(from: .now, by: 60)) { _ in nextClean }
        }
    }

    private func fact(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(Color(hex: 0xA3A8BC))
            Spacer()
            Text(value).fontWeight(.semibold)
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
                Button { state.openMain(.settings) } label: {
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
        return VStack(alignment: .leading, spacing: 14) {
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
                OutlineButton(title: "Open in Sweep") { state.openMain(.scan) }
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
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(Theme.mint)
                    .frame(width: 20, height: 20).background(Circle().fill(Theme.mint.opacity(0.16)))
                Text(state.scanStopped ? "Scan stopped" : "Scan finished").font(Theme.ui(13, .semibold))
                Text([state.scanDuration.map(Fmt.duration), "\(count) item\(count == 1 ? "" : "s")"].compactMap { $0 }.joined(separator: " · "))
                    .font(Theme.ui(11.5)).foregroundStyle(Theme.muted)
                Spacer()
                Button { state.menuPanel = .home } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.muted)
                        .frame(width: 22, height: 22).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Back")
            }
            if total > 0 {
                summary(total)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Nothing to clean").font(Theme.ui(14, .semibold))
                    Text("Sweep looked in every category and found nothing worth removing.")
                        .font(Theme.ui(12)).foregroundStyle(Color(hex: 0xA3A8BC)).fixedSize(horizontal: false, vertical: true)
                }
                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.border))
            }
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

    private func summary(_ total: Int64) -> some View {
        let parts: [(Risk, String)] = [(.safe, "rebuilt automatically"), (.review, "may hold your setup"), (.caution, "can't be restored")]
        let sizes = parts.map { state.found(risk: $0.0) }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(Fmt.gb(total)).font(Theme.number(32)).tracking(-0.8).foregroundStyle(Theme.accent)
                Text("found to clean").font(Theme.ui(12)).foregroundStyle(Color(hex: 0xA3A8BC))
            }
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
        let at = run.statuses.firstIndex { $0 == .running || $0 == .pending } ?? run.items.count
        let from = max(0, min(at - 3, run.items.count - 6))
        let rows = run.items.indices.dropFirst(from).prefix(6).map { i -> MenuRow in
            let item = run.items[i]
            switch run.statuses[i] {
            case .ok, .partial: return MenuRow(id: item.id, name: item.title, state: .done, size: Fmt.gb(item.size))
            case .running: return MenuRow(id: item.id, name: item.title, state: .running, size: "…")
            case .pending: return MenuRow(id: item.id, name: item.title, state: .queued, size: "")
            case .failed(let e): return MenuRow(id: item.id, name: item.title, state: .skipped, size: "Skipped", dimSize: true, help: e)
            }
        }
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(scheduled ? "Weekly Quick Clean" : "Cleaning").font(Theme.display(15, .bold))
                Spacer()
                Text(run.phase == .preparing ? "Finding items…" : "\(Fmt.gb(run.cleaned)) of \(Fmt.gb(run.total))")
                    .font(Theme.ui(11.5)).foregroundStyle(Color(hex: 0xA3A8BC)).monospacedDigit()
            }
            ProgressCard(progress: run.progress, label: run.mode == .trash ? "Moved to the Trash" : "Deleted",
                         value: run.cleaned, detail: run.phase == .preparing ? FS.pretty(run.current) : run.current)
            if !rows.isEmpty { RowsCard(rows: rows) }
            Spacer(minLength: 0)
            if scheduled {
                HStack(spacing: 8) {
                    OutlineButton(title: run.stopRequested ? "Stopping…" : "Stop") { run.stopRequested = true }
                        .disabled(run.stopRequested)
                    OutlineButton(title: "Open in Sweep") { state.openMain(.cleaning) }
                }
                Text("Started on schedule, \(WeeklySchedule.dayName(state.schedule.weekday)) \(WeeklySchedule.timeLabel(state.schedule.minutes)) · only your Quick Clean presets")
                    .font(Theme.ui(11)).foregroundStyle(Theme.muted).multilineTextAlignment(.center).frame(maxWidth: .infinity)
            } else {
                OutlineButton(title: "Open in Sweep") { state.openMain(.cleaning) }
                Text(run.mode == .trash ? "Everything goes to the Trash, so you can put it back." : "Deleted for good. Your tools rebuild these when needed.")
                    .font(Theme.ui(11)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity)
            }
        }
    }
}

private struct MenuCleanedPanel: View {
    @Environment(AppState.self) private var state
    var run: CleaningRun

    var body: some View {
        let waiting = run.waitingInTrash
        let duration = Fmt.duration((run.finished ?? Date()).timeIntervalSince(run.started))
        let skipped = run.failedCount > 0 ? " · \(run.failedCount) skipped" : ""
        let remaining = state.foundTotal
        let risky = state.found(risk: .review) + state.found(risk: .caution)
        return VStack(alignment: .leading, spacing: 14) {
            if !waiting { MenuDiskCard(pill: run.cleaned > 0 ? "+\(Fmt.gb(run.cleaned)) freed" : nil) }
            VStack(spacing: 6) {
                Image(systemName: "checkmark").font(.system(size: 18, weight: .heavy)).foregroundStyle(Theme.bg)
                    .frame(width: 40, height: 40).background(Circle().fill(Theme.accentDiag))
                Text(run.cleaned == 0 ? "Nothing cleaned" : waiting ? "\(Fmt.gb(run.trashedBytes)) in the Trash" : "\(Fmt.gb(run.cleaned)) freed")
                    .font(Theme.number(28)).tracking(-0.6).foregroundStyle(Theme.accent)
                    .lineLimit(1).minimumScaleFactor(0.7)
                Text((waiting ? "\(run.okCount) items moved there · \(duration)" : "\(run.okCount) items deleted · \(duration)") + skipped)
                    .font(Theme.ui(12)).foregroundStyle(Color(hex: 0xA3A8BC))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18).padding(.horizontal, 14)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.border))
            if waiting {
                HStack(spacing: 10) {
                    SymbolBox(symbol: "trash", color: Color(hex: 0xA3A8BC), fill: Color(hex: 0x1C2030))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Free the space now?").font(Theme.ui(12, .semibold))
                        Text("Deletes only these \(run.okCount) items from the Trash.").font(Theme.ui(11)).foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    SmallGradientButton(title: run.freeing ? "Freeing…" : "Free \(Fmt.gb(run.trashedBytes))") { state.freeTrashed(run) }
                        .disabled(run.freeing)
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.border))
            }
            if remaining > 0 {
                Notice(symbol: "exclamationmark.circle", color: Theme.amber,
                       text: remaining == risky ? "\(Fmt.gb(remaining)) of Review and Caution items waits for you to check."
                                                : "\(Fmt.gb(remaining)) more waits for you to review in Sweep.")
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                if remaining > 0 { OutlineButton(title: "Review the rest", height: 40) { state.openMain(.results) } }
                SmallGradientButton(title: "Done", height: 40, fullWidth: true) { state.menuPanel = .home }
            }
        }
    }
}

// MARK: - Pieces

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
    @State private var shown = 0.0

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
        .onAppear { withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: 1.4)) { shown = usedFraction } }
        .onChange(of: usedFraction) { _, v in withAnimation(.easeOut(duration: 0.6)) { shown = v } }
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
