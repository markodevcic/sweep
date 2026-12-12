import AppKit
import Observation
import SwiftUI

/// Lets a quit through: the menu bar's Quit Sweep, restarts and updates.
/// ⌘Q alone only closes the window while the menu bar icon is on.
enum QuitGate {
    static var allowed = false
}

/// The status item and the panel under it. Own AppKit pieces rather than `MenuBarExtra`, so the
/// panel can open by itself after ⌘Q and the icon can show progress and updates.
@MainActor
final class MenuBarController: NSObject {
    private let state: AppState
    private var item: NSStatusItem?
    private let panel: MenuPanelWindow
    private var monitors: [Any] = []
    private var spinTimer: Timer?
    private var spinAngle: CGFloat = 0
    /// Demo mode keeps the panel open, so it can be looked at without clicking around.
    private var pinned = false

    init(state: AppState) {
        self.state = state
        panel = MenuPanelWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 540),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        super.init()

        panel.isFloatingPanel = true
        panel.level = .popUpMenu
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .utilityWindow
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        let host = NSHostingView(rootView: MenuBarView().environment(state))
        host.frame = NSRect(x: 0, y: 0, width: 360, height: 540)
        panel.contentView = host
        panel.onEscape = { [weak self] in self?.close() }

        state.openMain = { [weak self] screen in self?.openMain(screen) }
        state.showMenu = { [weak self] in
            guard let self, self.item?.isVisible == true, self.item?.button?.window != nil else { return false }
            self.show()
            return true
        }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.setAccessibilityLabel("Sweep")
        self.item = item
        observe()
        refreshIcon()

        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { [weak self] note in
            guard let w = note.object as? NSWindow, w.canBecomeMain else { return }
            Task { @MainActor in self?.windowClosed(w) }
        }
        NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { note in
            guard let w = note.object as? NSWindow, w.canBecomeMain else { return }
            Task { @MainActor in
                if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
            }
        }

        if Demo.menuBar {
            pinned = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.show() }
        }
    }

    // MARK: Panel

    var isShown: Bool { panel.isVisible }

    @objc func toggle() {
        if panel.isVisible && !pinned { close() } else { show() }
    }

    func show() {
        guard let button = item?.button, let bw = button.window, item?.isVisible == true else {
            // No icon to hang the panel from: open the window instead.
            openMain(nil)
            return
        }
        let r = bw.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = bw.screen ?? NSScreen.main
        let visible = screen?.visibleFrame ?? .zero
        let size = panel.frame.size
        var x = r.midX - size.width / 2
        x = max(visible.minX + 8, min(x, visible.maxX - size.width - 8))
        panel.setFrameOrigin(NSPoint(x: x, y: r.minY - size.height - 6))
        if !panel.isVisible {
            state.menuOpened()
            panel.alphaValue = 1
            panel.makeKeyAndOrderFront(nil)
            panel.invalidateShadow()
            state.menuVisible = true
            button.highlight(true)
            addMonitors()
        }
    }

    func close() {
        guard panel.isVisible else { return }
        removeMonitors()
        panel.orderOut(nil)
        item?.button?.highlight(false)
        state.menuVisible = false
        state.menuClosed()
    }

    private func addMonitors() {
        removeMonitors()
        guard !pinned else { return }
        // A click in another app closes the panel, like a menu.
        if let g = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown], handler: { [weak self] _ in
            Task { @MainActor in self?.close() }
        }) { monitors.append(g) }
        // So does a click in Sweep's window. Not one in a menu the panel opened, like the day
        // and time pickers for the weekly run.
        if let l = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] e in
            guard let self else { return e }
            if let w = e.window, w !== self.panel, w !== self.item?.button?.window, w.canBecomeMain { self.close() }
            return e
        }) { monitors.append(l) }
    }

    private func removeMonitors() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
    }

    // MARK: Main window and ⌘Q

    func openMain(_ screen: Screen?) {
        if let screen { state.screen = screen }
        if !pinned { close() }
        NSApp.setActivationPolicy(.regular)
        if let open = state.openWindowAction {
            open(id: "main")
        } else {
            NSApp.windows.first { $0.canBecomeMain && $0 !== panel }?.makeKeyAndOrderFront(nil)
        }
        DispatchQueue.main.async { NSApp.activate(ignoringOtherApps: true) }
    }

    /// ⌘Q with the menu bar icon on: close the window, leave the Dock, keep running here.
    /// The first time, the panel opens to say so.
    func keepRunning() {
        for w in NSApp.windows where w.isVisible && w.canBecomeMain && w !== panel { w.close() }
        NSApp.setActivationPolicy(.accessory)
        if !Prefs.quitHandoffSeen {
            Prefs.quitHandoffSeen = true
            state.menuPanel = .handoff
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.show() }
        }
    }

    private func windowClosed(_ closing: NSWindow) {
        // After the close finishes: with no window left and the icon on, Sweep leaves the Dock.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.state.menuBarIcon else { return }
            let open = NSApp.windows.contains { $0 !== closing && $0 !== self.panel && $0.isVisible && $0.canBecomeMain }
            if !open { NSApp.setActivationPolicy(.accessory) }
        }
    }

    // MARK: Icon

    private enum Icon: Equatable {
        case normal(update: Bool, low: Bool)
        case busy
    }

    private var icon: Icon {
        let busy = state.scanning || (state.cleaning.map { $0.phase != .done } ?? false) || state.updater.isInstalling
        if busy { return .busy }
        let d = state.disk
        let low = d.free < Int64(Prefs.lowDiskGB) * 1_000_000_000 || d.usedFraction > 0.9
        return .normal(update: state.updater.notice != nil, low: low)
    }

    /// Redraws the icon and shows or hides it whenever what it depends on changes.
    private func observe() {
        withObservationTracking {
            _ = icon
            _ = state.menuBarIcon
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.refreshIcon()
                self?.observe()
            }
        }
    }

    private func refreshIcon() {
        item?.isVisible = state.menuBarIcon
        if !state.menuBarIcon && panel.isVisible { close() }
        let current = icon
        switch current {
        case .busy:
            if spinTimer == nil {
                let t = Timer(timeInterval: 1.0 / 15, repeats: true) { [weak self] _ in
                    Task { @MainActor in
                        guard let self else { return }
                        self.spinAngle -= 24
                        self.item?.button?.image = Self.spinner(angle: self.spinAngle)
                    }
                }
                RunLoop.main.add(t, forMode: .common)
                spinTimer = t
            }
            item?.button?.image = Self.spinner(angle: spinAngle)
            item?.button?.toolTip = state.scanning ? "Sweep · scanning" : "Sweep · cleaning"
        case .normal(let update, let low):
            spinTimer?.invalidate()
            spinTimer = nil
            item?.button?.image = Self.symbol(low ? "exclamationmark.circle" : "circle.dashed", dot: update)
            item?.button?.toolTip = update ? "Sweep · update ready" : low ? "Sweep · low on space" : "Sweep"
        }
    }

    private static let iconSize = NSSize(width: 18, height: 18)

    /// An SF Symbol drawn in the menu bar's text color, with a mint dot when an update is ready.
    private static func symbol(_ name: String, dot: Bool) -> NSImage {
        let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .regular)
        guard let base = NSImage(systemSymbolName: name, accessibilityDescription: "Sweep")?.withSymbolConfiguration(config) else {
            return NSImage()
        }
        guard dot else {
            base.isTemplate = true
            return base
        }
        // Not a template, so the dot keeps its color; the symbol is tinted at draw time to
        // follow the menu bar's appearance.
        let image = NSImage(size: iconSize, flipped: false) { rect in
            let s = base.size
            let symbolRect = NSRect(x: (rect.width - s.width) / 2, y: (rect.height - s.height) / 2, width: s.width, height: s.height)
            let tinted = NSImage(size: s, flipped: false) { r in
                base.draw(in: r)
                NSColor.labelColor.set()
                r.fill(using: .sourceAtop)
                return true
            }
            tinted.draw(in: symbolRect)
            let d = NSRect(x: rect.maxX - 8, y: rect.maxY - 8, width: 7.5, height: 7.5)
            NSColor.windowBackgroundColor.setStroke()
            NSColor(red: 0x4F / 255, green: 0xE3 / 255, blue: 0xC1 / 255, alpha: 1).setFill()
            let path = NSBezierPath(ovalIn: d)
            path.fill()
            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = "Sweep, update ready"
        return image
    }

    /// A ring with a turning arc, while Sweep scans, cleans or installs an update.
    private static func spinner(angle: CGFloat) -> NSImage {
        let image = NSImage(size: iconSize, flipped: false) { rect in
            let c = NSPoint(x: rect.midX, y: rect.midY)
            let r: CGFloat = 6.6
            NSColor.black.withAlphaComponent(0.3).setStroke()
            let track = NSBezierPath()
            track.appendArc(withCenter: c, radius: r, startAngle: 0, endAngle: 360)
            track.lineWidth = 1.9
            track.stroke()
            NSColor.black.setStroke()
            let arc = NSBezierPath()
            arc.appendArc(withCenter: c, radius: r, startAngle: angle, endAngle: angle + 115)
            arc.lineWidth = 1.9
            arc.lineCapStyle = .round
            arc.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Sweep is working"
        return image
    }
}

/// A borderless panel that takes key focus without bringing Sweep to the front.
final class MenuPanelWindow: NSPanel {
    var onEscape: () -> Void = {}
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onEscape() }
}
