import SwiftUI

/// Quick Clean's own page, laid out like Smart Scan: the run on the left, presets or items on the right.
/// Ready shows the presets and the weekly run; then it finds per preset, cleans, and shows what went.
struct QuickCleanView: View {
    @Environment(AppState.self) private var state

    enum Phase { case ready, finding, cleaning, done }

    private var run: CleaningRun? { state.lastQuickRun }

    private var phase: Phase {
        guard let run else { return .ready }
        switch run.phase {
        case .preparing: return .finding
        case .cleaning: return .cleaning
        case .done: return .done
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            TimelineView(.everyMinute) { _ in
                ScreenHeader(title: "Quick Clean", subtitle: subtitle) { headerButtons }
            }
            HStack(spacing: 16) {
                leftPanel.frame(width: 420)
                rightPanel
            }
            .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 24)
        }
        .animation(.easeInOut(duration: 0.35), value: phase)
        .onAppear { state.refreshQuickEstimate() }
    }

    private var subtitle: String {
        guard let run else { return "Safe items from your presets · no full scan" }
        switch phase {
        case .finding:
            return "Finding items · \(run.presetsDone) of \(run.presets.count) preset\(run.presets.count == 1 ? "" : "s")"
        case .cleaning:
            return "\(Fmt.gb(run.cleaned)) of \(Fmt.gb(run.total)) · \(run.doneCount) of \(run.items.count) items"
        default:
            let at = run.finished ?? Date()
            let when = Date().timeIntervalSince(at) < 60 ? "just now" : Fmt.ago(at)
            return (run.freed ? "Freed " : run.stopRequested ? "Stopped " : "Done ") + when + " · " + Fmt.duration(at.timeIntervalSince(run.started))
        }
    }

    @ViewBuilder private var headerButtons: some View {
        switch phase {
        case .ready:
            EmptyView()
        case .finding, .cleaning:
            if let run {
                GhostButton(title: run.stopRequested ? "Stopping…" : "Stop", height: 30) { run.stopRequested = true }
                    .disabled(run.stopRequested)
            }
        case .done:
            HStack(spacing: 8) {
                GhostButton(title: "Done", height: 30) { state.lastQuickRun = nil }
                    .help("Back to the presets")
                GhostButton(title: "Run again", symbol: "arrow.clockwise", height: 30) { state.quickCleanInWindow() }
                    .disabled(state.quickPresets.isEmpty || !(state.cleaning.map { $0.phase == .done } ?? true))
            }
        }
    }

    // MARK: Left panel

    private var leftPanel: some View {
        ZStack {
            switch phase {
            case .ready: QuickReadyHero().transition(.opacity)
            case .finding, .cleaning: if let run { QuickProgressHero(run: run).transition(.opacity) }
            case .done: if let run { QuickDoneHero(run: run).transition(.opacity.combined(with: .scale(scale: 0.97))) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 14).fill(
            EllipticalGradient(stops: [.init(color: Color(hex: 0x171A33), location: 0), .init(color: Color(hex: 0x10121A), location: 0.75)],
                               center: UnitPoint(x: 0.5, y: 0.4), startRadiusFraction: 0, endRadiusFraction: 0.85)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    // MARK: Right panel

    @ViewBuilder private var rightPanel: some View {
        if let run, phase != .ready {
            QuickRunList(run: run, phase: phase)
        } else {
            VStack(spacing: 16) {
                QuickPresetList()
                QuickWeeklyCard()
            }
        }
    }
}

// MARK: Ready

private struct QuickReadyHero: View {
    @Environment(AppState.self) private var state

    var body: some View {
        let empty = state.quickPresets.isEmpty
        let total = state.quickEstimate
        let busy = !(state.cleaning.map { $0.phase == .done } ?? true)
        VStack(spacing: 18) {
            PulseCore().frame(width: 260, height: 260)
            VStack(spacing: 8) {
                Text("QUICK CLEAN").font(Theme.ui(11)).tracking(1.2).foregroundStyle(Theme.muted)
                Text(empty ? "Pick a preset first" : total.map { "\(Fmt.gb($0)) ready to clean" } ?? "Measuring your presets…")
                    .font(Theme.display(26, .bold)).tracking(-0.5)
                    .contentTransition(.numericText())
                Text("Takes only Safe items from the presets you tick: caches and build output your tools rebuild on their own. "
                     + (state.deleteMode == .trash ? "All of it goes to the Trash first." : "It is deleted for good, as Settings say."))
                    .font(Theme.ui(13)).foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center).lineSpacing(3)
                    .frame(maxWidth: 330)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 12) {
                GradientButton(title: "Run Quick Clean" + (empty ? "" : total.map { " · " + Fmt.gb($0) } ?? ""), symbol: "bolt",
                               height: 44, pulse: !empty && !busy, fontSize: 14, padding: 22, pulseSpread: 8) { state.quickCleanInWindow() }
                    .disabled(empty || busy)
                    .opacity(empty || busy ? 0.45 : 1)
                HStack(spacing: 6) {
                    Text("\u{2325}\u{2318}K")
                        .font(Theme.ui(11)).foregroundStyle(Color(hex: 0xC9CDDC))
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Theme.card))
                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color(hex: 0x2A2F42)))
                    Text("from anywhere · " + lastRun).font(Theme.ui(12)).foregroundStyle(Theme.muted)
                }
            }
        }
    }

    /// The last Quick Clean in History, by hand or weekly.
    private var lastRun: String {
        guard let e = state.history.first(where: { $0.scope.hasPrefix("Quick Clean") || $0.scope.hasPrefix("Weekly Quick Clean") })
        else { return "Never run yet" }
        return "Last run \(Fmt.ago(e.date)), \(Fmt.gb(e.cleaned))"
    }
}

/// Rings with two slow pulses leaving a gradient core that holds a bolt.
private struct PulseCore: View {
    var body: some View {
        GeometryReader { g in
            let k = min(g.size.width, g.size.height) / 300
            ZStack {
                TimelineView(.animation) { tl in
                    Canvas { ctx, size in
                        let t = tl.date.timeIntervalSinceReferenceDate
                        let c = CGPoint(x: size.width / 2, y: size.height / 2)
                        func circle(_ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)) }
                        for r in [140.0, 105, 70] { ctx.stroke(circle(r * k), with: .color(Color(hex: 0x1F2438)), lineWidth: 1) }
                        for (offset, color, start) in [(0.0, Theme.mint, 0.55), (0.5, Theme.violet, 0.45)] {
                            let p = (t / 3.2 + offset).truncatingRemainder(dividingBy: 1)
                            ctx.stroke(circle((42 + 98 * p) * k), with: .color(color.opacity(start * (1 - p))), lineWidth: 1.5)
                        }
                    }
                }
                Circle()
                    .fill(Theme.accentDiag)
                    .frame(width: 84 * k, height: 84 * k)
                    .overlay(BigBolt(size: 30 * k))
                    .shadow(color: Theme.mint.opacity(0.25), radius: 18)
            }
            .frame(width: g.size.width, height: g.size.height)
        }
    }
}

/// A filled bolt that twitches every three seconds, like the one on Overview.
private struct BigBolt: View {
    var size: CGFloat
    var body: some View {
        TimelineView(.animation) { t in
            let p = t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3) / 3
            let angle: Double = p < 0.2 ? -12 * (p / 0.2) : p < 0.4 ? -12 + 22 * ((p - 0.2) / 0.2) : p < 0.6 ? 10 - 10 * ((p - 0.4) / 0.2) : 0
            Image(systemName: "bolt.fill").font(.system(size: size, weight: .bold)).foregroundStyle(Theme.bg)
                .rotationEffect(.degrees(angle))
        }
    }
}

/// The eight presets: tick to include, with what each holds now.
private struct QuickPresetList: View {
    @Environment(AppState.self) private var state
    /// Presets showing their items.
    @State private var open: Set<Preset> = []

    var body: some View {
        let picked = Preset.allCases.filter(state.quickPresets.contains)
        let top = Preset.allCases.compactMap { state.presetSize($0) }.max() ?? 0
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("PRESETS")
                Spacer()
                Text("\(picked.count) OF \(Preset.allCases.count) · " + (picked.isEmpty ? Fmt.gb(0) : state.quickEstimate.map(Fmt.gb) ?? "…"))
                    .contentTransition(.numericText())
            }
            .font(Theme.ui(11)).tracking(1).foregroundStyle(Theme.muted)
            .padding(.horizontal, 4).padding(.top, 2).padding(.bottom, 10)
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(Array(Preset.allCases.enumerated()), id: \.element) { i, p in
                        let found = state.quickItems.filter { $0.preset == p }
                        let unticked = found.filter { state.skipped.contains($0.skipKey) }.count
                        VStack(spacing: 2) {
                            PresetRow(preset: p, on: state.quickPresets.contains(p), size: state.presetSize(p), top: top,
                                      unticked: unticked, expanded: open.contains(p),
                                      expand: { withAnimation(.easeOut(duration: 0.2)) {
                                          if open.contains(p) { open.remove(p) } else { open.insert(p) }
                                      } }) {
                                if state.quickPresets.contains(p) { state.quickPresets.remove(p) } else { state.quickPresets.insert(p) }
                            }
                            if open.contains(p) {
                                PresetItems(items: found.sorted { $0.size > $1.size }, presetOn: state.quickPresets.contains(p))
                                    .transition(.opacity.combined(with: .move(edge: .top)))
                            }
                        }
                        .rise(Double(i) * 0.035)
                    }
                }
            }
            .scrollIndicators(.never)
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border))
    }
}

private struct PresetRow: View {
    var preset: Preset
    var on: Bool
    var size: Int64?
    var top: Int64
    /// Items unticked in this preset.
    var unticked: Int
    var expanded: Bool
    var expand: () -> Void
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        // The row and the arrow are two buttons side by side: a button inside another one hands
        // its click to the outer one, so the arrow would tick the preset.
        HStack(spacing: 0) {
            Button(action: action) {
                HStack(spacing: 12) {
                    CheckBox(on: on, size: 18)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(preset.title).font(Theme.ui(13, .medium)).lineLimit(1)
                        if unticked > 0 {
                            Text("\(unticked) left alone · " + preset.subtitle).font(Theme.ui(11)).foregroundStyle(Theme.amber).lineLimit(1)
                        } else {
                            Text(preset.subtitle).font(Theme.ui(11)).foregroundStyle(Theme.muted).lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color(hex: 0x1E2231))
                            if let size, size > 0 {
                                Capsule().fill(on ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color(hex: 0x3A3F55)))
                                    .frame(width: max(3, g.size.width * Double(size) / Double(max(1, top))))
                            }
                        }
                    }
                    .frame(width: 120, height: 4)
                    Group {
                        if let size {
                            Text(Fmt.gb(size)).font(Theme.number(13, .semibold))
                                .foregroundStyle(on && size > 0 ? Theme.text : Color(hex: 0x7A8099))
                        } else {
                            ProgressView().controlSize(.mini)
                        }
                    }
                    .frame(width: 64, alignment: .trailing)
                }
                .padding(.leading, 6).padding(.trailing, 8)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(on ? .isSelected : [])
            Button(action: expand) {
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(expanded ? Theme.text : Theme.muted)
                    .rotationEffect(.degrees(expanded ? 90 : 0))
                    .frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(expanded ? 0.06 : 0)))
                    .padding(.trailing, 6)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(expanded ? "Hide items" : "Show items, untick what to leave alone")
            .accessibilityLabel(expanded ? "Hide items" : "Show items")
        }
        .frame(height: 54)
        .background(RoundedRectangle(cornerRadius: 9).fill(
            on ? AnyShapeStyle(LinearGradient(colors: [Theme.mint.opacity(0.08), Theme.violet.opacity(0.04)], startPoint: .leading, endPoint: .trailing))
               : AnyShapeStyle(Color.white.opacity(hover ? 0.03 : 0))))
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.2), value: on)
    }
}

/// What a preset holds now, one tick each. Unticked items stay when Quick Clean runs, by hand
/// or weekly, and Smart Scan doesn't preselect them.
private struct PresetItems: View {
    @Environment(AppState.self) private var state
    var items: [CleanupItem]
    var presetOn: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if state.quickItemsMeasured == nil {
                note("Measuring…")
            } else if items.isEmpty {
                note("Nothing to clean here right now")
            } else {
                ForEach(items) { item in
                    PresetItemRow(item: item, on: !state.skipped.contains(item.skipKey), presetOn: presetOn) {
                        state.toggleSkipped(item)
                    }
                }
            }
        }
        .padding(.leading, 36).padding(.trailing, 6).padding(.bottom, 8)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(Theme.ui(11)).foregroundStyle(Theme.muted)
            .padding(.vertical, 6).padding(.horizontal, 6)
    }
}

private struct PresetItemRow: View {
    var item: CleanupItem
    var on: Bool
    var presetOn: Bool
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                CheckBox(on: on, size: 14)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title).font(Theme.ui(12, .medium)).lineLimit(1)
                        .foregroundStyle(on ? Theme.text : Theme.muted)
                    Text(item.location).font(Theme.ui(10)).foregroundStyle(Theme.dim).lineLimit(1).truncationMode(.middle)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(Fmt.gb(item.size)).font(Theme.number(12, .semibold))
                    .foregroundStyle(on && presetOn ? Color(hex: 0xC9CDDC) : Color(hex: 0x6F7590))
                    .strikethrough(!on, color: Color(hex: 0x6F7590))
            }
            .padding(.horizontal, 6)
            .frame(height: 36)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(hover ? 0.03 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(on ? "Untick to leave it alone" : "Left alone by Quick Clean · tick to clean it again")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The weekly run: same presets, on a day and time, on its own.
private struct QuickWeeklyCard: View {
    @Environment(AppState.self) private var state

    var body: some View {
        @Bindable var state = state
        let (sub, color): (String, Color) = !state.autoClean ? ("Off · runs only when you click", Theme.muted)
            : state.quickPresets.isEmpty ? ("Pick a preset first", Theme.amber)
            : ("Next: " + (state.nextAutoClean.map(Fmt.slot) ?? "—"), Theme.riskColor(.safe))
        HStack(spacing: 12) {
            Image(systemName: "calendar").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.mint)
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 9).fill(Theme.mint.opacity(0.14)))
            VStack(alignment: .leading, spacing: 2) {
                Text("Run every week").font(Theme.ui(13, .semibold))
                Text(sub).font(Theme.ui(11)).foregroundStyle(color).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            PickerPill(label: WeeklySchedule.dayName(state.schedule.weekday), help: "Day") {
                ForEach(WeeklySchedule.weekdays, id: \.self) { d in
                    Button(WeeklySchedule.dayName(d)) { state.schedule.weekday = d }
                }
            }
            Text("at").font(Theme.ui(12)).foregroundStyle(Color(hex: 0xA3A8BC))
            PickerPill(label: WeeklySchedule.timeLabel(state.schedule.minutes), help: "Time") {
                ForEach(WeeklySchedule.times, id: \.self) { m in
                    Button(WeeklySchedule.timeLabel(m)) { state.schedule.minutes = m }
                }
            }
            GradientSwitch(on: $state.autoClean).help("Run Quick Clean every week")
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border))
    }
}

// MARK: Running

private struct QuickProgressHero: View {
    var run: CleaningRun

    var body: some View {
        let finding = run.phase == .preparing
        let progress = finding ? Double(run.presetsDone) / Double(max(1, run.presets.count)) : run.progress
        let value = finding ? run.presetFound.values.reduce(0, +) : run.cleaned
        VStack(spacing: 18) {
            ZStack {
                Circle().stroke(Color(hex: 0x1F2438), lineWidth: 1).frame(width: 256, height: 256)
                Circle().stroke(Color(hex: 0x1E2231), lineWidth: 14).frame(width: 216, height: 216)
                Circle().trim(from: 0, to: max(0.001, progress))
                    .stroke(Theme.accentDiag, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: 216, height: 216)
                    .animation(.easeOut(duration: 0.4), value: progress)
                Circle().stroke(Color(hex: 0x1A1E2C), style: StrokeStyle(lineWidth: 1, dash: [2, 6])).frame(width: 172, height: 172)
                VStack(spacing: 2) {
                    Text("\(Int((progress * 100).rounded()))%").font(Theme.number(34)).tracking(-1).foregroundStyle(Theme.mint)
                        .monospacedDigit().contentTransition(.numericText())
                    Text(finding ? "finding items" : run.mode == .trash ? "cleaning" : "deleting")
                        .font(Theme.ui(11)).foregroundStyle(Theme.muted)
                }
            }
            .frame(width: 260, height: 260)
            VStack(spacing: 4) {
                Text(finding ? "FOUND SO FAR" : run.mode == .trash ? "MOVED TO THE TRASH" : "DELETED")
                    .font(Theme.ui(11)).tracking(1.2).foregroundStyle(Theme.muted)
                CountingBytes(value: Double(value), font: Theme.number(46))
                    .tracking(-1.5)
                    .foregroundStyle(Theme.accent)
                    .animation(.easeOut(duration: 0.6), value: value)
                Text(finding ? FS.pretty(run.current) : run.current)
                    .font(Theme.ui(12)).foregroundStyle(Theme.muted)
                    .lineLimit(1).truncationMode(.middle).frame(maxWidth: 340)
            }
            Text("You can leave this page. Sweep tells you when it\u{2019}s done.")
                .font(Theme.ui(11.5)).foregroundStyle(Color(hex: 0x6B7089))
        }
    }
}

/// Right side while it runs and after: presets while it looks, then every item and how it went.
private struct QuickRunList: View {
    var run: CleaningRun
    var phase: QuickCleanView.Phase

    var body: some View {
        let finding = phase == .finding
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(finding ? "PRESET" : phase == .cleaning ? "ITEM" : run.freed || run.mode == .permanent ? "DELETED FOR GOOD" : "WHAT WENT")
                Spacer()
                Text(finding ? "FOUND"
                     : phase == .done && run.okCount < run.items.count ? "\(run.okCount) OF \(run.items.count) ITEMS · \(Fmt.gb(run.cleaned))"
                     : "\(run.items.count) ITEMS · \(Fmt.gb(run.total))")
            }
            .font(Theme.ui(11)).tracking(1).foregroundStyle(Theme.muted)
            .padding(.horizontal, 4).padding(.top, 2).padding(.bottom, 10)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 2) {
                        if finding {
                            ForEach(Array(run.presets.enumerated()), id: \.element) { i, p in
                                let found = run.presetFound[p] ?? 0
                                RunRow(name: p.title, tag: p.subtitle,
                                       state: i < run.presetsDone ? .done : i == run.presetsDone ? .running : .queued,
                                       size: i < run.presetsDone ? (found > 0 ? Fmt.gb(found) : "Nothing") : i == run.presetsDone ? "…" : "",
                                       dim: i < run.presetsDone && found == 0)
                                    .rise(Double(i) * 0.04)
                            }
                        } else {
                            ForEach(Array(run.items.enumerated()), id: \.element.id) { i, item in
                                row(i, item).id(item.id).rise(min(0.4, Double(i) * 0.03))
                            }
                        }
                    }
                }
                .scrollIndicators(.never)
                .onChange(of: run.doneCount) { _, n in
                    guard phase == .cleaning, n > 8, n < run.items.count else { return }
                    withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo(run.items[n].id, anchor: .center) }
                }
            }
            if finding {
                Text(run.mode == .trash
                     ? "Then the Safe items it finds go to the Trash, biggest first. Review and Caution items never do."
                     : "Then the Safe items it finds are deleted, biggest first. Review and Caution items never are.")
                    .font(Theme.ui(11.5)).foregroundStyle(Theme.muted)
                    .padding(.horizontal, 4).padding(.top, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .top) { Rectangle().fill(Color(hex: 0x1F2334)).frame(height: 1) }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border))
    }

    private func row(_ i: Int, _ item: CleanupItem) -> some View {
        let tag = item.preset?.title ?? item.category.title
        switch run.statuses[i] {
        case .ok, .partial: return RunRow(name: item.title, tag: tag, state: .done, size: Fmt.gb(item.size))
        case .running: return RunRow(name: item.title, tag: tag, state: .running, size: "…")
        case .pending: return RunRow(name: item.title, tag: tag, state: .queued, size: run.stopRequested || phase == .done ? "Left" : Fmt.gb(item.size), dim: true)
        case .failed(let e): return RunRow(name: item.title, tag: tag, state: .skipped, size: "Skipped", dim: true, help: e)
        }
    }
}

private struct RunRow: View {
    enum State { case done, running, queued, skipped }
    var name: String
    var tag: String
    var state: State
    var size: String
    var dim = false
    var help: String? = nil

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                switch state {
                case .done:
                    RoundedRectangle(cornerRadius: 6).fill(Theme.mint.opacity(0.14))
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(Theme.mint)
                        .transition(.scale)
                case .running:
                    RoundedRectangle(cornerRadius: 6).fill(Theme.mint.opacity(0.06))
                    Spinner()
                case .queued:
                    Circle().fill(Color(hex: 0x3A3F55)).frame(width: 6, height: 6)
                case .skipped:
                    RoundedRectangle(cornerRadius: 6).fill(Theme.amber.opacity(0.12))
                    Image(systemName: "minus").font(.system(size: 10, weight: .heavy)).foregroundStyle(Theme.amber)
                }
            }
            .frame(width: 22, height: 22)
            Text(name)
                .font(Theme.ui(13, state == .running ? .semibold : .regular))
                .foregroundStyle(state == .queued ? Color(hex: 0x7A8099) : Theme.text)
                .lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(tag).font(Theme.ui(11.5)).foregroundStyle(Color(hex: 0x6B7089)).lineLimit(1)
                .frame(width: 150, alignment: .leading)
            Text(size).font(Theme.number(13, .semibold))
                .foregroundStyle(dim ? Color(hex: 0x4A5068) : Theme.text)
                .frame(width: 70, alignment: .trailing)
        }
        .padding(.horizontal, 4)
        .frame(height: 38)
        .help(help ?? "")
        .animation(.spring(response: 0.4), value: state)
    }
}

// MARK: Done

private struct QuickDoneHero: View {
    @Environment(AppState.self) private var state
    var run: CleaningRun
    @State private var shown = false

    var body: some View {
        let nothing = run.okCount == 0
        let presets = run.presets.count
        let skipped = run.skippedSuffix
        let duration = Fmt.duration((run.finished ?? Date()).timeIntervalSince(run.started))
        VStack(spacing: 18) {
            ZStack {
                Circle().fill(RadialGradient(colors: [Theme.mint.opacity(0.12), Theme.violet.opacity(0.06), .clear],
                                             center: .center, startRadius: 0, endRadius: 90))
                    .frame(width: 180, height: 180)
                Circle().stroke(Color(hex: 0x1F2438), lineWidth: 1).frame(width: 236, height: 236)
                Circle().trim(from: 0, to: shown ? 1 : 0)
                    .stroke(Theme.accentDiag, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: 200, height: 200)
                VStack(spacing: 6) {
                    Image(systemName: "checkmark").font(.system(size: 20, weight: .heavy)).foregroundStyle(Theme.bg)
                        .frame(width: 44, height: 44).background(Circle().fill(Theme.accentDiag))
                        .scaleEffect(shown ? 1 : 0.6).opacity(shown ? 1 : 0)
                    Text(nothing ? "Nothing" : Fmt.gb(run.cleaned)).font(Theme.number(32)).tracking(-1).foregroundStyle(Theme.accent)
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Text(nothing ? (run.failedCount > 0 ? "CLEANED" : "TO CLEAN") : run.freed ? "FREED" : run.waitingInTrash ? "IN THE TRASH" : "DELETED")
                        .font(Theme.ui(10.5)).tracking(1.1).foregroundStyle(Theme.muted)
                }
            }
            .frame(width: 240, height: 240)
            Text(nothing ? (run.failedCount > 0 ? run.nothingCleanedNote : "Your presets hold nothing right now.")
                 : "\(Fmt.items(run.okCount)) from \(presets) preset\(presets == 1 ? "" : "s") · "
                   + (run.freed ? "deleted for good" : duration) + skipped)
                .font(Theme.ui(12.5)).foregroundStyle(Theme.muted)
            if run.waitingInTrash {
                VStack(spacing: 10) {
                    GradientButton(title: run.freeing ? "Freeing…" : "Free \(Fmt.gb(run.trashedBytes))", symbol: "trash",
                                   height: 44, fontSize: 14, padding: 22) { state.freeTrashed(run) }
                        .disabled(run.freeing)
                    Text(run.okCount == 1 ? "Deletes only this item from the Trash. Or leave it there and put it back."
                         : "Deletes only these \(run.okCount) items from the Trash. Or leave them there and put any back.")
                        .font(Theme.ui(11.5)).foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.center).frame(maxWidth: 340)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if !nothing {
                VStack(spacing: 12) {
                    Text("\(Fmt.gb(state.disk.free)) free on this Mac now")
                        .font(Theme.ui(12, .semibold)).foregroundStyle(Theme.riskColor(.safe))
                        .padding(.horizontal, 11).padding(.vertical, 4)
                        .background(Capsule().fill(Theme.mint.opacity(0.13)))
                    GhostButton(title: "See it in History", symbol: "arrow.right", height: 40, fontSize: 13, padding: 18, radius: 10) {
                        state.screen = .history
                    }
                }
            }
        }
        .onAppear { withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: 1.0).delay(0.1)) { shown = true } }
    }
}
