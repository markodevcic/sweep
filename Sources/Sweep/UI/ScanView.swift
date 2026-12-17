import SwiftUI

struct ScanView: View {
    @Environment(AppState.self) private var state

    enum Phase { case ready, scanning, done }

    /// Ready until the first scan of this session, then the summary of the last one.
    private var phase: Phase {
        state.scanning ? .scanning : (state.scanDuration == nil ? .ready : .done)
    }

    var body: some View {
        VStack(spacing: 0) {
            TimelineView(.everyMinute) { _ in
                ScreenHeader(title: "Smart Scan", subtitle: subtitle) {
                    switch phase {
                    case .scanning: GhostButton(title: "Stop", height: 30) { state.stopScan() }
                    case .done: GhostButton(title: "Scan again", symbol: "arrow.clockwise", height: 30) { state.startScan() }
                    case .ready: EmptyView()
                    }
                }
            }
            HStack(spacing: 16) {
                leftPanel.frame(width: 420)
                rightPanel
            }
            .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 24)
        }
        .animation(.easeInOut(duration: 0.35), value: phase)
    }

    private var subtitle: String {
        let parallel = "\(ScanEngine.displayOrder.count) categories · in parallel"
        guard phase == .done, let d = state.scanDuration else { return parallel }
        if state.scanStopped { return "Stopped after \(Fmt.duration(d))" }
        return "Finished \(finishedAgo) · \(Fmt.duration(d))"
    }

    private var finishedAgo: String {
        guard let at = state.lastScan else { return "just now" }
        let s = Date().timeIntervalSince(at)
        if s < 60 { return "just now" }
        if s < 3600 { return "\(Int(s / 60)) min ago" }
        return Fmt.ago(at)
    }

    private var progress: Double {
        let done = state.categoryStatus.values.filter { $0 == .done }.count
        return state.categoryStatus.isEmpty ? 0 : Double(done) / Double(state.categoryStatus.count)
    }

    // MARK: Left panel

    private var leftPanel: some View {
        ZStack {
            switch phase {
            case .ready: ReadyHero().transition(.opacity)
            case .scanning: radar.transition(.opacity)
            case .done: ScanSummary().transition(.opacity.combined(with: .scale(scale: 0.97)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 14).fill(
            EllipticalGradient(stops: [.init(color: Color(hex: 0x171A33), location: 0), .init(color: Color(hex: 0x10121A), location: 0.75)],
                               center: UnitPoint(x: 0.5, y: 0.4), startRadiusFraction: 0, endRadiusFraction: 0.85)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var radar: some View {
        VStack(spacing: 16) {
            ZStack {
                RadarView(active: true).frame(width: 300, height: 300)
                Text("\(Int(progress * 100))%")
                    .font(Theme.number(15)).foregroundStyle(Theme.mint)
                    .contentTransition(.numericText())
            }
            VStack(spacing: 4) {
                Text("FOUND TO CLEAN").font(Theme.ui(11)).tracking(1.2).foregroundStyle(Theme.muted)
                CountingBytes(value: Double(state.foundTotal), font: Theme.number(46))
                    .tracking(-1.5)
                    .foregroundStyle(Theme.accent)
                    .animation(.easeOut(duration: 0.6), value: state.foundTotal)
                Text(FS.pretty(state.currentPath))
                    .font(Theme.ui(12)).foregroundStyle(Theme.muted)
                    .lineLimit(1).truncationMode(.tail).frame(maxWidth: 340)
            }
        }
    }

    // MARK: Right panel

    private var rightPanel: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(phase == .ready ? "WHAT SWEEP CHECKS" : "CATEGORY")
                Spacer()
                Text(phase == .ready ? "\(ScanEngine.displayOrder.count) CATEGORIES" : "FOUND")
                    .padding(.trailing, phase == .done ? 22 : 0)
            }
            .font(Theme.ui(11)).tracking(1).foregroundStyle(Theme.muted)
            .padding(.horizontal, 4).padding(.top, 2).padding(.bottom, 10)
            ScrollView {
                VStack(spacing: 2) {
                    switch phase {
                    case .ready:
                        ForEach(Array(ScanEngine.displayOrder.enumerated()), id: \.element) { i, c in
                            CheckScopeRow(category: c).rise(Double(i) * 0.035)
                        }
                    case .scanning:
                        ForEach(Array(ScanEngine.displayOrder.enumerated()), id: \.element) { i, c in
                            CategoryScanRow(category: c, status: state.categoryStatus[c] ?? .queued, found: state.categoryFound[c] ?? 0)
                                .rise(Double(i) * 0.04)
                        }
                    case .done:
                        let found = state.foundByCategory
                        let top = found.values.max() ?? 0
                        ForEach(Array(ScanEngine.displayOrder.enumerated()), id: \.element) { i, c in
                            SummaryRow(category: c, found: found[c] ?? 0, top: top, index: i) {
                                state.resultsCategory = c
                                state.screen = .results
                            }
                        }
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

// MARK: Ready

/// Before the first scan: an idle radar with a gradient core, a short promise and the start button.
private struct ReadyHero: View {
    @Environment(AppState.self) private var state

    var body: some View {
        VStack(spacing: 20) {
            IdleRadar().frame(width: 280, height: 280)
            VStack(spacing: 8) {
                Text("SMART SCAN").font(Theme.ui(11)).tracking(1.2).foregroundStyle(Theme.muted)
                Text("Find what\u{2019}s safe to clean").font(Theme.display(26, .bold)).tracking(-0.5)
                Text("Checks \(ScanEngine.displayOrder.count) categories in parallel, usually in under a minute. Nothing is deleted until you review it.")
                    .font(Theme.ui(13)).foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center).lineSpacing(3)
                    .frame(maxWidth: 320)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 12) {
                GradientButton(title: "Start Smart Scan", symbol: "magnifyingglass", height: 44, pulse: true,
                               fontSize: 14, padding: 22, pulseSpread: 8) { state.startScan() }
                HStack(spacing: 6) {
                    Text("\u{2318}R")
                        .font(Theme.ui(11)).foregroundStyle(Color(hex: 0xC9CDDC))
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Theme.card))
                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color(hex: 0x2A2F42)))
                    Text("to start · " + (state.lastScan.map { "Last scan \(Fmt.ago($0))" } ?? "First scan on this Mac"))
                        .font(Theme.ui(12)).foregroundStyle(Theme.muted)
                }
            }
        }
    }
}

/// The radar at rest: rings, dim blips and two slow pulses leaving a gradient core.
private struct IdleRadar: View {
    private static let blips: [(CGFloat, CGFloat, CGFloat, Color)] = [
        (205, 92, 4, Theme.violet), (96, 210, 6, Theme.amber), (230, 200, 3, Theme.mint),
        (80, 96, 5, Theme.blue), (170, 245, 3.5, Theme.coral)
    ]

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
                        var cross = Path()
                        cross.move(to: CGPoint(x: c.x, y: c.y - 140 * k)); cross.addLine(to: CGPoint(x: c.x, y: c.y + 140 * k))
                        cross.move(to: CGPoint(x: c.x - 140 * k, y: c.y)); cross.addLine(to: CGPoint(x: c.x + 140 * k, y: c.y))
                        ctx.stroke(cross, with: .color(Color(hex: 0x1A1E2F)), lineWidth: 1)
                        for (x, y, r, color) in Self.blips {
                            let pt = CGPoint(x: c.x + (x - 150) * k, y: c.y + (y - 150) * k)
                            ctx.fill(Path(ellipseIn: CGRect(x: pt.x - r * k, y: pt.y - r * k, width: r * 2 * k, height: r * 2 * k)),
                                     with: .color(color.opacity(0.35)))
                        }
                        // Two pulses 1.6 s apart, 42 → 140 over 3.2 s.
                        for (offset, color, start) in [(0.0, Theme.mint, 0.55), (0.5, Theme.violet, 0.45)] {
                            let p = (t / 3.2 + offset).truncatingRemainder(dividingBy: 1)
                            ctx.stroke(circle((42 + 98 * p) * k), with: .color(color.opacity(start * (1 - p))), lineWidth: 1.5)
                        }
                    }
                }
                Circle()
                    .fill(LinearGradient(colors: [Theme.mint, Theme.violet], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 84 * k, height: 84 * k)
                    .overlay(Image(systemName: "magnifyingglass").font(.system(size: 30 * k, weight: .bold)).foregroundStyle(Theme.bg))
                    .shadow(color: Theme.mint.opacity(0.25), radius: 18)
            }
            .frame(width: g.size.width, height: g.size.height)
        }
    }
}

/// One line per category: what Sweep looks at, before the first scan.
private struct CheckScopeRow: View {
    var category: CategoryID

    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2.5).fill(category.color)
                .frame(width: 8, height: 8)
                .frame(width: 22, height: 22)
            Text(category.title).font(Theme.ui(13)).lineLimit(1)
                .frame(width: 170, alignment: .leading)
            Text(category.scope).font(Theme.ui(12)).foregroundStyle(Theme.muted).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 4)
        .frame(height: 40)
    }
}

// MARK: Done

/// After a scan: a ring split by category, the total, the Safe / Review / Caution split and the way to Results.
private struct ScanSummary: View {
    @Environment(AppState.self) private var state
    @State private var drawn = false

    private struct Segment: Identifiable {
        var id: CategoryID
        var from: CGFloat
        var to: CGFloat
        var color: Color
        var index: Int
    }

    private var segments: [Segment] {
        let found = state.foundByCategory.filter { $0.value > 0 }.sorted { $0.value > $1.value }
        let total = CGFloat(found.reduce(0) { $0 + $1.value })
        guard total > 0 else { return [] }
        let gap: CGFloat = 3 / (2 * .pi * 100)
        var start: CGFloat = 0
        var out: [Segment] = []
        for (i, f) in found.enumerated() {
            let arc = CGFloat(f.value) / total
            if arc - gap > 0.8 / (2 * .pi * 100) {
                out.append(Segment(id: f.key, from: start, to: start + arc - gap, color: f.key.color, index: i))
            }
            start += arc
        }
        return out
    }

    var body: some View {
        let total = state.foundTotal
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [Theme.mint.opacity(0.10), Theme.violet.opacity(0.06), .clear],
                                         center: .center, startRadius: 0, endRadius: 90))
                    .frame(width: 180, height: 180)
                Circle().stroke(Color(hex: 0x1F2438), lineWidth: 1).frame(width: 236, height: 236)
                Circle().stroke(Color(hex: 0x1F2438), lineWidth: 1).frame(width: 164, height: 164)
                Circle().stroke(Color(hex: 0x1A1E2C), lineWidth: 16).frame(width: 200, height: 200)
                ForEach(segments) { s in
                    Circle()
                        .trim(from: s.from, to: drawn ? s.to : s.from)
                        .stroke(s.color, style: StrokeStyle(lineWidth: 16, lineCap: .butt))
                        .rotationEffect(.degrees(-90))
                        .frame(width: 200, height: 200)
                        .animation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.9).delay(Double(s.index) * 0.06), value: drawn)
                }
                VStack(spacing: 4) {
                    ZStack {
                        Circle().fill(Theme.mint.opacity(0.14))
                        Image(systemName: "checkmark").font(.system(size: 12, weight: .heavy)).foregroundStyle(Theme.mint)
                    }
                    .frame(width: 28, height: 28)
                    .scaleEffect(drawn ? 1 : 0.6).opacity(drawn ? 1 : 0)
                    .animation(.spring(response: 0.45, dampingFraction: 0.6).delay(0.7), value: drawn)
                    Text(total > 0 ? Fmt.gb(total) : "All clean")
                        .font(Theme.number(total > 0 ? 32 : 26)).tracking(-1)
                        .foregroundStyle(Theme.accent)
                    Text(total > 0 ? "FOUND TO CLEAN" : "NOTHING TO CLEAN").font(Theme.ui(10.5)).tracking(1.1).foregroundStyle(Theme.muted)
                }
            }
            .frame(width: 240, height: 240)

            Text(summaryLine).font(Theme.ui(12.5)).foregroundStyle(Theme.muted)

            if total > 0 {
                RiskSplit(values: Risk.allCases.map { ($0, state.found(risk: $0)) })
                    .frame(width: 320)
                GradientButton(title: "Review results", trailingSymbol: "arrow.right", height: 44, fontSize: 14, padding: 22) {
                    state.screen = .results
                }
                .padding(.top, 4)
            }
        }
        .onAppear { drawn = true }
    }

    private var summaryLine: String {
        let visible = state.items.filter { !$0.isBlocked }
        let cats = Set(visible.map(\.category)).count
        let what = "\(visible.count) \(visible.count == 1 ? "item" : "items") in \(cats) \(cats == 1 ? "category" : "categories")"
        let d = Fmt.duration(state.scanDuration ?? 0)
        return (state.scanStopped ? "Stopped after \(d)" : "Finished in \(d)") + " · " + what
    }
}

/// A thin bar split by risk and a three-column legend under it.
private struct RiskSplit: View {
    var values: [(Risk, Int64)]

    private func color(_ r: Risk) -> Color {
        switch r {
        case .safe: Theme.mint
        case .review: Theme.amber
        case .caution: Theme.coral
        }
    }

    var body: some View {
        let total = max(1, values.reduce(0) { $0 + $1.1 })
        let shown = values.filter { $0.1 > 0 }
        VStack(spacing: 12) {
            GeometryReader { g in
                let free = g.size.width - CGFloat(max(0, shown.count - 1)) * 2
                HStack(spacing: 2) {
                    ForEach(shown, id: \.0) { r, v in
                        RoundedRectangle(cornerRadius: 3).fill(color(r))
                            .frame(width: free * CGFloat(v) / CGFloat(total))
                    }
                }
            }
            .frame(height: 6)
            HStack(spacing: 8) {
                ForEach(values, id: \.0) { r, v in
                    VStack(spacing: 3) {
                        HStack(spacing: 6) {
                            Circle().fill(color(r)).frame(width: 8, height: 8)
                            Text(r.label).font(Theme.ui(11.5)).foregroundStyle(Theme.muted)
                        }
                        Text(Fmt.gb(v)).font(Theme.number(16, .semibold))
                            .foregroundStyle(v > 0 ? Theme.text : Theme.dim)
                    }
                    .frame(maxWidth: .infinity)
                    .help(r.explanation)
                }
            }
        }
    }
}

/// A finished category: its share of the largest one, the size, and a way into Results.
private struct SummaryRow: View {
    var category: CategoryID
    var found: Int64
    var top: Int64
    var index: Int
    var open: () -> Void
    @State private var hover = false
    @State private var grown = false

    var body: some View {
        if found > 0 {
            Button(action: open) { row }
                .buttonStyle(.plain)
                .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
                .help("Open \(category.title) in Results")
        } else {
            row
        }
    }

    private var row: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 6).fill(found > 0 ? Theme.mint.opacity(0.14) : Color(hex: 0x1A1E2A))
                if found > 0 {
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(Theme.mint)
                } else {
                    RoundedRectangle(cornerRadius: 1).fill(Color(hex: 0x4A5068)).frame(width: 8, height: 2)
                }
            }
            .frame(width: 22, height: 22)
            Text(category.title)
                .font(Theme.ui(13))
                .foregroundStyle(found > 0 ? Theme.text : Color(hex: 0x7A8099))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Group {
                if found > 0 {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color(hex: 0x1E2231))
                            Capsule().fill(category.color)
                                .frame(width: grown ? g.size.width * max(0.03, CGFloat(found) / CGFloat(max(top, 1))) : 0)
                        }
                    }
                    .frame(height: 4)
                } else {
                    Text("Nothing found").font(Theme.ui(11.5)).foregroundStyle(Color(hex: 0x6B7089))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(width: 120)
            Text(found > 0 ? Fmt.gb(found) : "\u{2014}")
                .font(Theme.number(13, .semibold))
                .foregroundStyle(found > 0 ? Theme.text : Color(hex: 0x4A5068))
                .frame(width: 64, alignment: .trailing)
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(hover ? Theme.text : Color(hex: 0x5A6078))
                .opacity(found > 0 ? 1 : 0)
                .frame(width: 12)
        }
        .padding(.horizontal, 4)
        .frame(height: 38)
        .background(RoundedRectangle(cornerRadius: 8).fill(hover ? Color(hex: 0x181C29) : .clear))
        .contentShape(Rectangle())
        .rise(Double(index) * 0.035)
        .onAppear {
            withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.8).delay(0.2 + Double(index) * 0.035)) { grown = true }
        }
    }
}

/// Spinner from the design: a ring with one quarter missing.
struct Spinner: View {
    var size: CGFloat = 12
    var color: Color = Theme.mint
    var body: some View {
        TimelineView(.animation) { t in
            Circle().trim(from: 0, to: 0.75)
                .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .butt))
                .frame(width: size - 2, height: size - 2)
                .rotationEffect(.degrees(t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.8) / 0.8 * 360))
        }
        .frame(width: size, height: size)
    }
}

private struct CategoryScanRow: View {
    var category: CategoryID
    var status: CategoryStatus
    var found: Int64

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                switch status {
                case .done:
                    RoundedRectangle(cornerRadius: 6).fill(Theme.mint.opacity(0.14))
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(Theme.mint)
                        .transition(.scale)
                case .running:
                    RoundedRectangle(cornerRadius: 6).fill(Theme.mint.opacity(0.06))
                    Spinner()
                case .queued:
                    Circle().fill(Color(hex: 0x3A3F55)).frame(width: 6, height: 6)
                }
            }
            .frame(width: 22, height: 22)
            Text(category.title)
                .font(Theme.ui(13, status == .running ? .semibold : .regular))
                .foregroundStyle(status == .queued ? Color(hex: 0x7A8099) : Theme.text)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            ScanBar(status: status).frame(width: 110, height: 4)
            sizeLabel.frame(width: 70, alignment: .trailing)
        }
        .padding(.horizontal, 4)
        .frame(height: 38)
        .animation(.spring(response: 0.4), value: status)
        .animation(.easeOut, value: found)
    }

    @ViewBuilder private var sizeLabel: some View {
        switch status {
        case .queued:
            Text("")
        case .running:
            TimelineView(.animation) { t in
                let p = t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1)
                Text(found > 0 ? Fmt.gb(found) : "…")
                    .font(Theme.number(13, .semibold)).foregroundStyle(Theme.mint)
                    .opacity(0.35 + 0.65 * (0.5 - 0.5 * cos(p * 2 * .pi)))
            }
        case .done:
            Text(found > 0 ? Fmt.gb(found) : "—")
                .font(Theme.number(13, .semibold)).foregroundStyle(found > 0 ? Theme.text : Theme.dim)
                .contentTransition(.numericText())
        }
    }
}

/// Progress bar: full gradient when done, a 60% shimmering bar while running, empty when queued.
private struct ScanBar: View {
    var status: CategoryStatus

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(hex: 0x1E2231))
                switch status {
                case .done:
                    Capsule().fill(Theme.accent).transition(.scale(scale: 0, anchor: .leading))
                case .running:
                    TimelineView(.animation) { t in
                        // A 200 pt gradient band sliding through a 60% wide bar.
                        let p = t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.2) / 1.2
                        LinearGradient(colors: [Color(hex: 0x1E2231), Theme.mint, Color(hex: 0x1E2231)], startPoint: .leading, endPoint: .trailing)
                            .frame(width: 200)
                            .offset(x: -200 + 400 * p - 100)
                            .frame(width: g.size.width * 0.6, alignment: .leading)
                            .clipShape(Capsule())
                    }
                case .queued:
                    EmptyView()
                }
            }
        }
        .clipShape(Capsule())
    }
}

/// Radar from the design: three rings, crosshair, a 60° sweep that brightens towards the rim,
/// five blips that light up as the line passes them and a pulse growing from the core.
struct RadarView: View {
    var active: Bool

    private static let blips: [(CGFloat, CGFloat, CGFloat, Color)] = [
        (205, 92, 4, Theme.violet), (96, 210, 6, Theme.amber), (230, 200, 3, Theme.mint),
        (80, 96, 5, Theme.blue), (170, 245, 3.5, Theme.coral)
    ]
    /// One turn of the line, in seconds.
    private static let turn = 3.0

    var body: some View {
        TimelineView(.animation(paused: !active)) { tl in
            Canvas { ctx, size in
                let t = tl.date.timeIntervalSinceReferenceDate
                let k = min(size.width, size.height) / 300
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                func circle(_ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)) }

                for r in [140.0, 105, 70] { ctx.stroke(circle(r * k), with: .color(Color(hex: 0x1F2438)), lineWidth: 1) }
                var cross = Path()
                cross.move(to: CGPoint(x: c.x, y: c.y - 140 * k)); cross.addLine(to: CGPoint(x: c.x, y: c.y + 140 * k))
                cross.move(to: CGPoint(x: c.x - 140 * k, y: c.y)); cross.addLine(to: CGPoint(x: c.x + 140 * k, y: c.y))
                ctx.stroke(cross, with: .color(Color(hex: 0x1A1E2F)), lineWidth: 1)

                if active {
                    // Leading edge, clockwise from 12 o'clock; the wedge trails it by 60°.
                    let beam = (t.truncatingRemainder(dividingBy: Self.turn) / Self.turn) * 2 * .pi + .pi / 3
                    var wedge = Path()
                    wedge.move(to: c)
                    wedge.addArc(center: c, radius: 140 * k, startAngle: .radians(beam - .pi / 3 - .pi / 2),
                                 endAngle: .radians(beam - .pi / 2), clockwise: false)
                    wedge.closeSubpath()
                    ctx.fill(wedge, with: .radialGradient(Gradient(colors: [Theme.mint.opacity(0), Theme.mint.opacity(0.35)]),
                                                         center: c, startRadius: 0, endRadius: 140 * k))
                    var line = Path()
                    line.move(to: c)
                    line.addLine(to: CGPoint(x: c.x + sin(beam) * 140 * k, y: c.y - cos(beam) * 140 * k))
                    ctx.stroke(line, with: .color(Theme.mint), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                }

                let beam = active ? (t.truncatingRemainder(dividingBy: Self.turn) / Self.turn) * 2 * .pi + .pi / 3 : 0
                for (x, y, r, color) in Self.blips {
                    // Lights up the moment the line crosses it, then fades over the rest of the turn.
                    // Angles run clockwise from 12 o'clock, like the line's.
                    let angle = atan2(x - 150, 150 - y)
                    let since = active ? (beam - angle).truncatingRemainder(dividingBy: 2 * .pi) : 0
                    let p = active ? (since < 0 ? since + 2 * .pi : since) / (2 * .pi) : 1
                    let o = 0.12 + 0.88 * pow(1 - p, 2.2)
                    let pt = CGPoint(x: c.x + (x - 150) * k, y: c.y + (y - 150) * k)
                    if active && p < 0.25 {
                        // A short ring as it is hit.
                        let g = (r + 10 * p / 0.25) * k
                        ctx.stroke(Path(ellipseIn: CGRect(x: pt.x - g, y: pt.y - g, width: g * 2, height: g * 2)),
                                   with: .color(color.opacity(0.6 * (1 - p / 0.25))), lineWidth: 1.5)
                    }
                    let rr = r * k * (1 + 0.35 * pow(1 - p, 6))
                    ctx.fill(Path(ellipseIn: CGRect(x: pt.x - rr, y: pt.y - rr, width: rr * 2, height: rr * 2)),
                             with: .color(color.opacity(active ? o : 0.3)))
                }

                ctx.fill(circle(36 * k), with: .color(Theme.bg))
                ctx.stroke(circle(36 * k), with: .color(Color(hex: 0x2A2F45)), lineWidth: 1)
                if active {
                    let p = t.truncatingRemainder(dividingBy: 2.4) / 2.4
                    ctx.stroke(circle((36 + 104 * p) * k), with: .color(Theme.mint.opacity(0.8 * (1 - p))), lineWidth: 2)
                }
            }
        }
    }
}
