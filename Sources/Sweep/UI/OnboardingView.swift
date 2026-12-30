import AppKit
import SwiftUI

struct OnboardingView: View {
    @Environment(AppState.self) private var state
    @State private var roots = Prefs.projectRoots

    var body: some View {
        ZStack {
            EllipticalGradient(stops: [.init(color: Color(hex: 0x1B1636), location: 0), .init(color: Theme.bg, location: 0.7)],
                               center: UnitPoint(x: 0.3, y: 0.4), startRadiusFraction: 0, endRadiusFraction: 0.75)
                .ignoresSafeArea()
            HStack(spacing: 56) {
                FloatingOrb().frame(width: 520)
                content.rise(0).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 72)
        }
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in state.refreshDisk() }
    }

    private var content: some View {
        let granted = state.fullDiskAccess
        return VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 10) {
                Text("WELCOME TO SWEEP").font(Theme.ui(11, .semibold)).tracking(1.4).foregroundStyle(Theme.mint)
                Text("Clear out everything your Mac can rebuild on its own.")
                    .font(Theme.display(40, .bold)).tracking(-1).lineSpacing(0)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Caches, builds, simulators, old SDKs and Docker. Sweep finds it all, explains what each item is, and deletes nothing without your OK.")
                    .font(Theme.ui(14)).lineSpacing(14 * 0.6 - 4).foregroundStyle(Color(hex: 0xA3A8BC))
                    .frame(maxWidth: 460, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 8) {
                StepRow(number: 1, title: "Allow Full Disk Access",
                        subtitle: granted ? "Granted. Sweep can see Library, Containers and Xcode data." : "Without it, Sweep can't see Library, Containers or Xcode data.",
                        style: granted ? .done : .active, status: granted ? "Granted" : "Waiting")
                Button(action: chooseFolders) {
                    StepRow(number: 2, title: "Choose your project folders",
                            subtitle: "Suggested: " + roots.joined(separator: ", "), style: .idle, status: "Change…")
                }
                .buttonStyle(.plain)
                StepRow(number: 3, title: "First scan", subtitle: "Takes about a minute. Read-only, changes nothing.", style: .idle, status: nil)
            }
            .frame(maxWidth: 480)
            HStack(spacing: 10) {
                if granted {
                    GradientButton(title: "Start first scan", symbol: "arrow.right", height: 40) { finish(scan: true) }
                } else {
                    GradientButton(title: "Open System Settings", height: 40) { FullDiskAccessHelper.shared.start(state) }
                    GhostButton(title: "Continue without it", height: 40, fontSize: 13, padding: 16, radius: 10) { finish(scan: false) }
                }
            }
            if !granted && state.fullDiskAccessNeedsRestart {
                HStack(spacing: 10) {
                    Text("Full Disk Access is on. macOS applies it after Sweep restarts.")
                        .font(Theme.ui(11)).foregroundStyle(Color(hex: 0xA3A8BC))
                    GhostButton(title: "Restart Sweep", height: 26, fontSize: 11, padding: 10, radius: 7) { Disk.relaunch() }
                }
                .transition(.opacity)
            } else {
                Text(granted ? "Full Disk Access is on. You can change it any time in System Settings."
                             : Disk.fullDiskAccessByHand
                             ? "Opens Privacy & Security and shows the steps next to it. Sweep comes back once it's on."
                             : "Opens Full Disk Access with a Sweep icon to drag into the list. Sweep comes back once it's on.")
                    .font(Theme.ui(11)).foregroundStyle(Theme.muted)
            }
        }
        .animation(.spring(response: 0.4), value: granted)
        .animation(.easeOut(duration: 0.25), value: state.fullDiskAccessNeedsRestart)
    }

    private func chooseFolders() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Use folders"
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        roots = panel.urls.map { FS.pretty($0.path) }
        Prefs.projectRoots = roots
    }

    private func finish(scan: Bool) {
        Prefs.onboarded = true
        Notifier.requestPermission()
        withAnimation(.easeInOut(duration: 0.5)) { state.onboarded = true }
        if scan { state.startScan() }
    }
}

private struct StepRow: View {
    enum Style { case active, done, idle }
    var number: Int
    var title: String
    var subtitle: String
    var style: Style
    var status: String?
    @State private var pulse = false

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                switch style {
                case .active:
                    Circle().fill(Theme.mint.opacity(pulse ? 0 : 0.45)).padding(pulse ? -10 : 0)
                    Circle().fill(Theme.mint)
                    Text("\(number)").font(Theme.ui(12, .bold)).foregroundStyle(Theme.bg)
                case .done:
                    Circle().fill(Theme.mint.opacity(0.15))
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(Theme.mint)
                case .idle:
                    Circle().fill(Color(hex: 0x232738))
                    Text("\(number)").font(Theme.ui(12, .bold)).foregroundStyle(Color(hex: 0xA3A8BC))
                }
            }
            .frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.ui(13, .semibold))
                Text(subtitle).font(Theme.ui(12)).foregroundStyle(Color(hex: 0xA3A8BC)).lineLimit(2).truncationMode(.middle)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if let status {
                Text(status).font(Theme.ui(11))
                    .foregroundStyle(style == .active ? Color(hex: 0xFFD38A) : style == .done ? Theme.mint : Theme.muted)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 12).fill(style == .active ? Theme.mint.opacity(0.07) : Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(style == .active ? Theme.mint.opacity(0.35) : Theme.border))
        .contentShape(Rectangle())
        .onAppear {
            guard style == .active else { return }
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { pulse = true }
        }
    }
}

/// The onboarding orb: glowing core, two counter-rotating arcs, a dotted outer track with
/// three orbiting dots and a few twinkling stars. The whole thing floats up and down.
struct FloatingOrb: View {
    var body: some View {
        TimelineView(.animation) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                func circle(_ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)) }
                func rotated(_ deg: Double, _ draw: (inout GraphicsContext) -> Void) {
                    var g = ctx
                    g.translateBy(x: c.x, y: c.y); g.rotate(by: .degrees(deg)); g.translateBy(x: -c.x, y: -c.y)
                    draw(&g)
                }

                // Soft violet glow, breathing between r 80 and 100.
                let glowR = 90 + 10 * sin(t / 5 * 2 * .pi)
                var glow = ctx
                glow.addFilter(.blur(radius: 18))
                glow.fill(circle(glowR), with: .color(Theme.violet.opacity(0.35)))

                ctx.fill(circle(62), with: .radialGradient(
                    Gradient(stops: [.init(color: Color(hex: 0xC9FFF1), location: 0), .init(color: Theme.mint, location: 0.35),
                                     .init(color: Color(hex: 0x3B2F9E, alpha: 0), location: 1)]),
                    center: CGPoint(x: c.x, y: c.y - 6), startRadius: 0, endRadius: 68))

                let arcGrad = GraphicsContext.Shading.linearGradient(Gradient(colors: [Theme.mint, Theme.violet]),
                                                                    startPoint: CGPoint(x: c.x - 120, y: c.y - 120), endPoint: CGPoint(x: c.x + 120, y: c.y + 120))
                rotated(t / 6 * 360) { g in
                    g.stroke(circle(120), with: arcGrad, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [180, 574]))
                }
                rotated(-t / 11 * 360) { g in
                    g.stroke(circle(150), with: .color(Theme.violet.opacity(0.5)),
                             style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [60, 120, 20, 200]))
                }
                ctx.stroke(circle(182), with: .color(Color(hex: 0x2A2F45)), style: StrokeStyle(lineWidth: 1, dash: [2, 8]))

                rotated(t / 18 * 360) { g in
                    for (dx, dy, r, col) in [(0.0, -182.0, 4.0, Theme.mint), (182, 0, 3, Theme.violet), (-128, 128, 2.5, Theme.amber)] {
                        g.fill(Path(ellipseIn: CGRect(x: c.x + dx - r, y: c.y + dy - r, width: r * 2, height: r * 2)), with: .color(col))
                    }
                }

                for (x, y, r, dur, begin) in [(120.0, 120.0, 1.5, 3.0, 0.0), (330, 100, 1.2, 4, 1), (350, 330, 1.5, 3.5, 0.5), (90, 250, 1, 2.6, 1.4)] {
                    let p = ((t - begin).truncatingRemainder(dividingBy: dur) + dur).truncatingRemainder(dividingBy: dur) / dur
                    let o = p < 0.5 ? p * 2 : 2 - p * 2
                    let pt = CGPoint(x: c.x + x - 220, y: c.y + y - 220)
                    ctx.fill(Path(ellipseIn: CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)), with: .color(Theme.text.opacity(o)))
                }
            }
            .frame(width: 440, height: 440)
            .offset(y: -8 * (0.5 - 0.5 * cos(t / 6 * 2 * .pi)))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
