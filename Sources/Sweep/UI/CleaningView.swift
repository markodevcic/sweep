import SwiftUI

struct CleaningView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        if let run = state.cleaning {
            HStack(spacing: 0) {
                ZStack {
                    EllipticalGradient(colors: [Color(hex: 0x1A1638), Theme.bg], center: UnitPoint(x: 0.5, y: 0.45),
                                       startRadiusFraction: 0, endRadiusFraction: 0.42)
                    switch run.phase {
                    case .preparing: preparing(run)
                    case .cleaning: cleaning(run)
                    case .done: DoneView(run: run)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                LogPanel(run: run).frame(width: 360)
            }
            .animation(.spring(response: 0.5), value: run.phase)
        } else {
            Text("Nothing is being cleaned.").foregroundStyle(Theme.muted)
        }
    }

    private func preparing(_ run: CleaningRun) -> some View {
        VStack(spacing: 18) {
            RadarView(active: true).frame(width: 220, height: 220)
            Text("Finding Quick Clean items…").font(Theme.ui(15, .semibold))
            Text(run.current).font(Theme.ui(12)).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle).frame(maxWidth: 360)
        }
    }

    private func cleaning(_ run: CleaningRun) -> some View {
        VStack(spacing: 22) {
            ZStack {
                VortexView(progress: run.progress).frame(width: 360, height: 360)
                Text("\(Int(run.progress * 100))%").font(Theme.number(13, .semibold)).foregroundStyle(Color(hex: 0xA3A8BC))
                    .contentTransition(.numericText())
            }
            VStack(spacing: 4) {
                Text(run.mode == .trash ? "MOVED TO TRASH" : "FREED").font(Theme.ui(11)).tracking(1.2).foregroundStyle(Theme.muted)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    CountingBytes(value: Double(run.cleaned), font: Theme.number(48))
                        .tracking(-1.5)
                        .animation(.easeOut(duration: 0.5), value: run.cleaned)
                    Text("/ \(Fmt.gb(run.total))").font(Theme.number(20)).foregroundStyle(Theme.dim)
                }
                Text(run.current.isEmpty ? " " : (run.mode == .trash ? "Moving to Trash: " : "Deleting: ") + run.current)
                    .font(Theme.ui(12)).foregroundStyle(Color(hex: 0xA3A8BC))
                    .lineLimit(1).truncationMode(.middle).frame(maxWidth: 420)
            }
        }
    }
}

/// Particles spiral into a dark core while the outer ring fills.
struct VortexView: View {
    var progress: Double
    @State private var shown = 0.0

    var body: some View {
        ZStack {
            GeometryReader { g in
                let k = g.size.width / 360
                ZStack {
                    Circle().stroke(Color(hex: 0x1C2033), lineWidth: 10 * k).padding(30 * k)
                    Circle().trim(from: 0, to: shown)
                        .stroke(LinearGradient(colors: [Theme.mint, Theme.violet], startPoint: .topLeading, endPoint: .bottomTrailing),
                                style: StrokeStyle(lineWidth: 10 * k, lineCap: .round))
                        .rotationEffect(.degrees(-90)).padding(30 * k)
                }
            }
            TimelineView(.animation) { tl in
                Canvas { ctx, size in
                    let t = tl.date.timeIntervalSinceReferenceDate
                    let k = size.width / 360
                    let c = CGPoint(x: size.width / 2, y: size.height / 2)
                    // Three quarter arcs spinning at different speeds (design: r120/90/60).
                    let arcs: [(CGFloat, Double, Color)] = [(120, 2.2, Theme.mint.opacity(0.5)), (90, 1.6, Theme.violet.opacity(0.6)),
                                                            (60, 1.1, Theme.mint.opacity(0.7))]
                    for (r, dur, color) in arcs {
                        let a = (t / dur).truncatingRemainder(dividingBy: 1) * 2 * .pi - .pi / 2
                        var arc = Path()
                        arc.addArc(center: c, radius: r * k, startAngle: .radians(a), endAngle: .radians(a + .pi / 2), clockwise: false)
                        ctx.stroke(arc, with: .color(color), style: StrokeStyle(lineWidth: 1.5 * k, lineCap: .round))
                    }
                    // 14 glowing particles, each sucked from outside the ring to the core on a curved path.
                    let colors = [Theme.mint, Theme.violet, Theme.amber, Theme.blue]
                    for i in 0..<14 {
                        let dur = 1.6 + Double(i % 4) * 0.25
                        let local = t - Double(i) * 0.13
                        let p = (local / dur).truncatingRemainder(dividingBy: 1)
                        let u = Self.bezier(p < 0 ? p + 1 : p)
                        let a = Double(i) / 14 * 2 * .pi, R = 170 + Double(i % 3) * 8
                        let start = CGPoint(x: 180 + cos(a) * R, y: 180 + sin(a) * R)
                        let ctrl = CGPoint(x: 180 + cos(a + 1.2) * 80, y: 180 + sin(a + 1.2) * 80)
                        let m = 1 - u
                        let x = m * m * start.x + 2 * m * u * ctrl.x + u * u * 180
                        let y = m * m * start.y + 2 * m * u * ctrl.y + u * u * 180
                        let pp = p < 0 ? p + 1 : p
                        let alpha = pp < 0.25 ? Self.bezier(pp / 0.25) : 1 - Self.bezier((pp - 0.25) / 0.75)
                        let d = (4 + Double(i % 3) * 2) * k
                        let rect = CGRect(x: x * k - d / 2, y: y * k - d / 2, width: d, height: d)
                        let color = colors[i % colors.count]
                        ctx.drawLayer { l in
                            l.opacity = alpha
                            l.addFilter(.shadow(color: color, radius: 4 * k))
                            l.fill(Path(ellipseIn: rect), with: .color(color))
                        }
                    }
                    let core = 44 * k
                    ctx.fill(Path(ellipseIn: CGRect(x: c.x - core, y: c.y - core, width: core * 2, height: core * 2)),
                             with: .radialGradient(Gradient(stops: [.init(color: .black, location: 0), .init(color: Color(hex: 0x120F28), location: 0.7),
                                                                    .init(color: Theme.violet.opacity(0.22), location: 0.9),
                                                                    .init(color: Theme.violet.opacity(0), location: 1)]),
                                                   center: c, startRadius: 0, endRadius: core))
                }
            }
        }
        .onAppear { shown = progress }
        .onChange(of: progress) { _, v in withAnimation(.easeOut(duration: 0.6)) { shown = v } }
    }

    /// CSS cubic-bezier(.5, 0, .9, .6): progress along the path for time fraction x.
    static func bezier(_ x: Double) -> Double {
        let (x1, y1, x2, y2) = (0.5, 0.0, 0.9, 0.6)
        var s = x
        for _ in 0..<8 {
            let bx = 3 * (1 - s) * (1 - s) * s * x1 + 3 * (1 - s) * s * s * x2 + s * s * s - x
            let dx = 3 * (1 - s) * (1 - s) * x1 + 6 * (1 - s) * s * (x2 - x1) + 3 * s * s * (1 - x2)
            if abs(dx) < 1e-6 { break }
            s = min(1, max(0, s - bx / dx))
        }
        return 3 * (1 - s) * (1 - s) * s * y1 + 3 * (1 - s) * s * s * y2 + s * s * s
    }
}

private struct DoneView: View {
    @Environment(AppState.self) private var state
    var run: CleaningRun
    @State private var burst = false
    @State private var pop = false

    var body: some View {
        VStack(spacing: 22) {
            ZStack {
                ForEach(0..<2) { i in
                    Circle().strokeBorder(i == 0 ? Theme.mint : Theme.violet, lineWidth: 2)
                        .frame(width: 200, height: 200)
                        .scaleEffect(burst ? 1.8 : 0.6).opacity(burst ? 0 : 0.9)
                        .animation(.easeOut(duration: 1.6).repeatForever(autoreverses: false).delay(Double(i) * 0.5), value: burst)
                }
                Circle().fill(Theme.accentDiag).frame(width: 132, height: 132)
                    .shadow(color: Theme.mint.opacity(0.45), radius: 30)
                    .overlay(Image(systemName: run.failedCount == run.items.count && !run.items.isEmpty ? "xmark" : "checkmark")
                        .font(.system(size: 50, weight: .bold)).foregroundStyle(Theme.bg))
                    .scaleEffect(pop ? 1 : 0.6).opacity(pop ? 1 : 0)
            }
            .frame(width: 200, height: 200)
            VStack(spacing: 6) {
                Text("DONE").font(Theme.ui(11)).tracking(1.2).foregroundStyle(Theme.mint)
                if run.items.isEmpty {
                    Text("Nothing to clean").font(Theme.number(40)).tracking(-1)
                    Text("Your Quick Clean presets found nothing safe to remove.").font(Theme.ui(13)).foregroundStyle(Color(hex: 0xA3A8BC))
                } else {
                    Text("\(Fmt.gb(run.cleaned)) \(run.waitingInTrash ? "moved to Trash" : "freed")").font(Theme.number(44)).tracking(-1.2)
                        .lineLimit(1).fixedSize()
                    Text("Now free: \(Fmt.gb(run.freeAfter)), was \(Fmt.gb(run.freeBefore)) · took \(Fmt.duration((run.finished ?? Date()).timeIntervalSince(run.started)))"
                         + (run.failedCount > 0 ? " · \(run.failedCount) skipped" : ""))
                        .font(Theme.ui(13)).foregroundStyle(Color(hex: 0xA3A8BC))
                    if run.waitingInTrash {
                        Text("The space comes back once these items leave the Trash.").font(Theme.ui(12)).foregroundStyle(Theme.amber)
                    }
                }
            }
            .rise(0.2)
            HStack(spacing: 10) {
                GhostButton(title: "View log", height: 40, fontSize: 13, padding: 16, radius: 10) { state.screen = .history }
                if run.waitingInTrash {
                    GhostButton(title: "Back to overview", height: 40, fontSize: 13, padding: 16, radius: 10) { state.screen = .overview }
                    GradientButton(title: run.freeing ? "Freeing…" : "Free \(Fmt.gb(run.trashedBytes))", symbol: "trash", padding: 20) { state.freeTrashed(run) }
                        .disabled(run.freeing)
                        .help("Deletes only these items from the Trash, for good")
                } else {
                    GradientButton(title: "Back to overview", padding: 20) { state.screen = .overview }
                }
            }
            .rise(0.35)
        }
        .onAppear {
            withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: 0.6)) { pop = true }
            burst = true
        }
    }
}

private struct LogPanel: View {
    var run: CleaningRun

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Cleanup log").font(Theme.ui(13, .semibold))
                Spacer()
                Text("\(run.doneCount) / \(run.items.count)").font(Theme.ui(11)).foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 18).frame(height: 56)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(run.items.enumerated()), id: \.element.id) { i, item in
                            LogRow(item: item, status: run.statuses[i]).id(i)
                        }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 10)
                }
                .onChange(of: run.doneCount) { _, n in withAnimation { proxy.scrollTo(min(n, max(run.items.count - 1, 0)), anchor: .center) } }
            }
        }
        .background(Color(hex: 0x0E1018))
        .overlay(alignment: .leading) { Rectangle().fill(Theme.line).frame(width: 1) }
    }
}

private struct LogRow: View {
    var item: CleanupItem
    var status: CleaningRun.Status
    @State private var spin = false

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                switch status {
                case .ok, .partial:
                    Circle().fill(Theme.mint.opacity(0.15))
                    Image(systemName: "checkmark").font(.system(size: 8, weight: .black)).foregroundStyle(Theme.mint)
                case .failed:
                    Circle().fill(Theme.coral.opacity(0.15))
                    Image(systemName: "xmark").font(.system(size: 9, weight: .black)).foregroundStyle(Theme.coral)
                case .running:
                    Circle().trim(from: 0, to: 0.75).stroke(Theme.mint, lineWidth: 2).frame(width: 10, height: 10)
                        .rotationEffect(.degrees(spin ? 360 : 0))
                        .onAppear { withAnimation(.linear(duration: 0.7).repeatForever(autoreverses: false)) { spin = true } }
                case .pending:
                    Circle().strokeBorder(Color(hex: 0x33384D), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                }
            }
            .frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).lineLimit(1)
                if case .failed(let e) = status { Text(e).font(Theme.ui(10)).foregroundStyle(Theme.coral).lineLimit(1) }
                if case .partial(let e) = status { Text(e).font(Theme.ui(10)).foregroundStyle(Theme.amber).lineLimit(1) }
            }
            Spacer()
            if item.size > 0 { Text(Fmt.gb(item.size)).font(Theme.number(12, .semibold)) }
        }
        .font(Theme.ui(12, status == .running ? .semibold : .regular))
        .foregroundStyle(status == .pending ? Color(hex: 0x7A8099) : status == .running ? Theme.text : Color(hex: 0xC9CDDB))
        .padding(.horizontal, 8).frame(minHeight: 34)
        .background(RoundedRectangle(cornerRadius: 7).fill(status == .running ? Color(hex: 0x161A28) : .clear))
        .animation(.easeOut(duration: 0.2), value: status)
    }
}
