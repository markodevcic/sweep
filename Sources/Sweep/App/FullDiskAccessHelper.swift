import AppKit
import Observation
import SwiftUI

/// macOS has no API to request Full Disk Access: the user has to switch it on in System Settings.
/// This makes that as short as possible: it opens the right pane, floats a small card next to
/// System Settings that says what to do there, and brings Sweep back by itself once access is on.
/// Up to macOS 27.2 the card has a Sweep icon to drag into the list; later ones take no dragged
/// apps, so it lists the steps instead.
@MainActor
final class FullDiskAccessHelper {
    static let shared = FullDiskAccessHelper()

    private var panel: NSPanel?
    private var timer: Timer?
    private var started = Date()
    private var sawSettings = false
    private var missingTicks = 0
    private var ticks = 0
    private var checking = false
    private weak var state: AppState?
    private let model = HelperModel()

    /// The card is up, so someone is changing Full Disk Access right now.
    var isActive: Bool { timer != nil }

    func start(_ state: AppState) {
        self.state = state
        if !Demo.enabled { Disk.openFullDiskAccessSettings() }
        started = Date()
        sawSettings = false
        missingTicks = 0
        ticks = 0
        model.dropped = false
        model.granted = false
        model.restarting = false
        showPanel()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        panel?.orderOut(nil)
        panel = nil
    }

    // MARK: Polling

    private func tick() {
        if Disk.hasFullDiskAccess {
            granted()
            return
        }
        ticks += 1
        if ticks % 4 == 0 { checkFreshProcess() }
        if let frame = settingsWindowFrame() {
            sawSettings = true
            missingTicks = 0
            place(next: frame)
        } else if sawSettings {
            // System Settings was closed without granting access.
            missingTicks += 1
            if missingTicks >= 4 { stop() }
        } else if Date().timeIntervalSince(started) > 8 {
            stop()
        }
        if Date().timeIntervalSince(started) > 15 * 60 { stop() }
    }

    /// This process may only get access after a restart, so ask what a new one would have.
    private func checkFreshProcess() {
        guard !checking else { return }
        checking = true
        Task {
            let on = await Disk.freshProcessHasFullDiskAccess()
            checking = false
            guard on, isActive else { return }
            if Disk.hasFullDiskAccess { granted() } else { grantedAfterRestart() }
        }
    }

    private func grantedAfterRestart() {
        timer?.invalidate()
        timer = nil
        state?.fullDiskAccessNeedsRestart = true
        let restart = state?.canRestart ?? false
        model.restarting = restart
        withAnimation(.spring(response: 0.35)) { model.granted = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
            self?.panel?.orderOut(nil)
            self?.panel = nil
            // Something may have started meanwhile; Settings then offers the restart.
            if restart, self?.state?.canRestart == true { Disk.relaunch() } else { Self.bringSweepForward() }
        }
    }

    private func granted() {
        timer?.invalidate()
        timer = nil
        withAnimation(.spring(response: 0.35)) { model.granted = true }
        state?.refreshDisk()
        state?.loadUsage()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [weak self] in
            self?.panel?.orderOut(nil)
            self?.panel = nil
            Self.bringSweepForward()
        }
    }

    private static func bringSweepForward() {
        NSApp.activate(ignoringOtherApps: true)
        // Activation can be refused while another app is in use, so also lift the window itself.
        let windows = NSApp.windows.filter { $0.isVisible && $0.canBecomeMain }
        windows.forEach { $0.orderFrontRegardless() }
        windows.first?.makeKey()
    }

    // MARK: Panel

    private func showPanel() {
        if panel == nil {
            let host = NSHostingView(rootView: HelperCard(model: model) { [weak self] in self?.stop() })
            let p = NSPanel(contentRect: NSRect(origin: .zero, size: host.fittingSize),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isFloatingPanel = true
            p.level = .floating
            p.hidesOnDeactivate = false
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.contentView = host
            panel = p
        }
        // Until System Settings shows up, wait near the right edge of the screen.
        if let p = panel, let vis = NSScreen.main?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: vis.maxX - p.frame.width - 24, y: vis.midY))
            p.orderFrontRegardless()
        }
    }

    /// Puts the card beside the System Settings window, on whichever side has room.
    private func place(next settings: CGRect) {
        guard let p = panel else { return }
        let size = p.frame.size
        let screen = NSScreen.screens.first { $0.frame.intersects(settings) } ?? NSScreen.main
        guard let vis = screen?.visibleFrame else { return }
        let gap: CGFloat = 14
        var origin = NSPoint(x: settings.maxX + gap, y: settings.maxY - 90 - size.height)
        var side = HelperModel.Side.right
        if origin.x + size.width > vis.maxX {
            origin.x = settings.minX - gap - size.width
            side = .left
        }
        if origin.x < vis.minX {
            origin = NSPoint(x: settings.midX - size.width / 2, y: settings.minY - gap - size.height)
            side = .below
            if origin.y < vis.minY { origin.y = settings.minY + 24 }
        }
        origin.y = min(max(origin.y, vis.minY + 8), vis.maxY - size.height - 8)
        if model.side != side { model.side = side }
        if abs(p.frame.origin.x - origin.x) > 1 || abs(p.frame.origin.y - origin.y) > 1 {
            p.setFrameOrigin(origin)
        }
        p.orderFrontRegardless()
    }

    /// Frame of the main System Settings window in AppKit screen coordinates.
    /// Reads only owner and bounds, which needs no Screen Recording permission.
    private func settingsWindowFrame() -> CGRect? {
        let pids = Set(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").map(\.processIdentifier))
        guard !pids.isEmpty,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return nil }
        let frames = list.compactMap { w -> CGRect? in
            guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, pids.contains(pid),
                  (w[kCGWindowLayer as String] as? Int) == 0,
                  let dict = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: dict), r.width > 300, r.height > 200
            else { return nil }
            return r
        }
        guard let cg = frames.max(by: { $0.width * $0.height < $1.width * $1.height }),
              let primary = NSScreen.screens.first else { return nil }
        return CGRect(x: cg.minX, y: primary.frame.height - cg.maxY, width: cg.width, height: cg.height)
    }
}

@Observable
final class HelperModel {
    enum Side { case right, left, below }
    var side: Side = .right
    var dropped = false
    var granted = false
    /// Access is on and Sweep restarts to use it.
    var restarting = false
}

// MARK: Card

private struct HelperCard: View {
    let model: HelperModel
    var close: () -> Void

    var body: some View {
        Group {
            if Disk.fullDiskAccessByHand && !model.granted { StepList(side: model.side) } else { dragOrDone }
        }
        .padding(.horizontal, 18).padding(.vertical, 16)
        .background(RoundedRectangle(cornerRadius: 14).fill(LinearGradient(
            colors: [Color(hex: 0x18162C), Color(hex: 0x10121A)], startPoint: .top, endPoint: .bottom)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color(hex: 0x2A2F45)))
        .overlay(alignment: .topTrailing) {
            if !model.granted {
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.muted)
                        .frame(width: 22, height: 22).contentShape(Rectangle())
                }
                .buttonStyle(.plain).padding(6).help("Close")
            }
        }
        .foregroundStyle(Theme.text)
        .preferredColorScheme(.dark)
        .fixedSize()
    }

    private var dragOrDone: some View {
        HStack(spacing: 14) {
            if model.side != .left { BouncingArrow(side: model.side) }
            ZStack {
                if model.granted {
                    Circle().fill(Theme.accentDiag).frame(width: 56, height: 56)
                        .overlay(Image(systemName: "checkmark").font(.system(size: 24, weight: .bold)).foregroundStyle(Theme.bg))
                        .transition(.scale.combined(with: .opacity))
                } else {
                    DashedPulse()
                    DragIcon { ok in if ok { withAnimation(.spring(response: 0.35)) { model.dropped = true } } }
                        .frame(width: 56, height: 56)
                        .help("Drag into the Full Disk Access list")
                }
            }
            .frame(width: 76, height: 76)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(Theme.display(15, .semibold))
                Text(subtitle).font(Theme.ui(11)).foregroundStyle(Color(hex: 0xA3A8BC))
                    .fixedSize(horizontal: false, vertical: true)
                if !model.granted {
                    Text("If macOS asks, choose Quit & Reopen.").font(Theme.ui(10)).foregroundStyle(Theme.dim)
                }
            }
            .frame(width: 200, alignment: .leading)
            if model.side == .left { BouncingArrow(side: .left) }
        }
    }

    private var title: String {
        model.granted ? "Full Disk Access is on" : model.dropped ? "Now switch Sweep on" : "Drag Sweep into the list"
    }

    private var subtitle: String {
        model.granted ? (model.restarting ? "Restarting Sweep to use it…" : "Taking you back to Sweep…")
            : model.dropped ? "Flip the switch next to Sweep. Sweep comes back by itself."
            : "Drop this icon on the Full Disk Access list, then switch it on."
    }
}

/// The way through System Settings from macOS 27.3 on, with its buttons named as they are there.
private struct StepList: View {
    var side: HelperModel.Side

    var body: some View {
        let folder = Bundle.main.bundleURL.deletingLastPathComponent().path
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                BouncingArrow(side: side)
                Text("Turn on Full Disk Access").font(Theme.display(15, .semibold))
            }
            .padding(.trailing, 18)
            step(1, plain("Click ") + name("Full Disk Access") + plain(" in the list, not Files & Folders."))
            step(2, plain("Click ") + name("+") + plain(" and choose ") + name("Sweep")
                 + plain(folder == "/Applications" ? " in Applications." : " in \(FS.pretty(folder))."))
            step(3, plain("Click ") + name("Bypass System Protections") + plain(", confirm each point, then ")
                 + name("Turn On Full Disk Access") + plain("."))
            step(4, plain("If macOS asks, click ") + name("Quit Now") + plain(". Sweep opens again by itself."))
            Text("macOS suggests single folders first. With those Sweep still can't see Mail, Safari, other apps' data or what's in the Trash.")
                .font(Theme.ui(10.5)).foregroundStyle(Theme.muted).lineSpacing(1.5)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: 290, alignment: .leading)
    }

    private func step(_ n: Int, _ text: Text) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Text("\(n)").font(Theme.number(11)).foregroundStyle(Theme.mint)
                .frame(width: 18, height: 18)
                .background(Circle().fill(Theme.mint.opacity(0.13)))
            text.lineSpacing(1.5).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func plain(_ s: String) -> Text { Text(s).font(Theme.ui(12)).foregroundColor(Color(hex: 0xC9CDDB)) }
    private func name(_ s: String) -> Text { Text(s).font(Theme.ui(12, .semibold)).foregroundColor(Theme.text) }
}

/// Loops with phaseAnimator, which moves only the arrow. An endless withAnimation would also take
/// in the card's first layout, and the text would keep sliding along.
private struct BouncingArrow: View {
    var side: HelperModel.Side

    var body: some View {
        let symbol = side == .right ? "arrow.left" : side == .left ? "arrow.right" : "arrow.up"
        Image(systemName: symbol).font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.mint)
            .phaseAnimator([CGFloat(0), -5]) { arrow, d in
                arrow.offset(x: side == .right ? d : side == .left ? -d : 0, y: side == .below ? d : 0)
            } animation: { _ in .easeInOut(duration: 0.6) }
    }
}

private struct DashedPulse: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 18)
            .strokeBorder(Theme.mint, style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
            .phaseAnimator([false, true]) { frame, on in
                frame.opacity(on ? 0.35 : 0.8).scaleEffect(on ? 1.04 : 0.96)
            } animation: { _ in .easeInOut(duration: 1.1) }
    }
}

/// The app icon as a drag source carrying Sweep.app's file URL, which System Settings accepts.
private struct DragIcon: NSViewRepresentable {
    var onEnd: (Bool) -> Void

    func makeNSView(context: Context) -> DragIconView {
        let v = DragIconView()
        v.onEnd = onEnd
        return v
    }

    func updateNSView(_ v: DragIconView, context: Context) { v.onEnd = onEnd }
}

final class DragIconView: NSView, NSDraggingSource {
    var onEnd: ((Bool) -> Void)?
    private let url = Bundle.main.bundleURL
    private lazy var icon = NSWorkspace.shared.icon(forFile: url.path)
    private var dragging = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        icon.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: dragging ? 0.4 : 1)
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

    override func mouseDragged(with event: NSEvent) {
        guard !dragging else { return }
        dragging = true
        needsDisplay = true
        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        item.setDraggingFrame(bounds, contents: icon)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .link, .generic] : []
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        dragging = false
        needsDisplay = true
        onEnd?(operation != [])
    }
}
