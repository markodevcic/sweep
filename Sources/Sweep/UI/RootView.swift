import SwiftUI

struct RootView: View {
    @Environment(AppState.self) private var state
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            if state.onboarded {
                HStack(spacing: 0) {
                    SidebarView()
                    ZStack {
                        switch state.screen {
                        case .overview: OverviewView()
                        case .scan: ScanView()
                        case .quickClean: QuickCleanView()
                        case .results: ResultsView()
                        case .history: HistoryView()
                        case .settings: SettingsView()
                        case .cleaning: CleaningView()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity)
                    .id(state.screen)
                }
                .animation(.easeOut(duration: 0.2), value: state.screen)
                .blur(radius: state.showConfirm || showUpdate ? 3 : 0)
                if state.showConfirm { ConfirmOverlay().transition(.opacity) }
            } else {
                OnboardingView()
            }
            if showUpdate { UpdateOverlay().transition(.opacity) }
        }
        .foregroundStyle(Theme.text)
        .focusEffectDisabled()
        .preferredColorScheme(.dark)
        .frame(minWidth: 1100, minHeight: 720)
        .animation(.easeOut(duration: 0.2), value: state.showConfirm)
        .animation(.easeOut(duration: 0.2), value: showUpdate)
        .ignoresSafeArea()
        .onAppear { state.openWindowAction = openWindow }
        // Coming back from Finder or System Settings, where the Trash or Full Disk Access may have changed.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            state.refreshDisk()
            state.refreshTrash()
        }
    }

    private var showUpdate: Bool { state.updater.showSheet && state.updater.release != nil }
}

struct SidebarView: View {
    @Environment(AppState.self) private var state

    private let nav: [(Screen, String, String)] = [
        (.overview, "Overview", "chart.pie"),
        (.scan, "Smart Scan", "magnifyingglass"),
        (.quickClean, "Quick Clean", "bolt"),
        (.results, "Results", "list.bullet"),
        (.history, "History", "clock.arrow.circlepath"),
        (.settings, "Settings", "slider.horizontal.3")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                LogoMark()
                Text("Sweep").font(Theme.display(17, .bold)).tracking(-0.2)
            }
            .padding(.horizontal, 6)
            .padding(.top, 46)
            .padding(.bottom, 20)

            VStack(spacing: 2) {
                ForEach(nav, id: \.0) { screen, title, symbol in
                    NavRow(title: title, symbol: symbol, active: isActive(screen), badge: badge(for: screen)) {
                        state.screen = screen
                    }
                }
            }
            Spacer()
            if let version = state.updater.notice {
                UpdateNotice(version: version, compact: true) { state.updater.showSheet = true }
                    .padding(.bottom, 10)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
            DiskCard()
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 14)
        .frame(width: 216)
        .frame(maxHeight: .infinity)
        .background(Theme.sidebar)
        .overlay(alignment: .trailing) { Rectangle().fill(Color(hex: 0x1E2230)).frame(width: 1) }
        .animation(.easeOut(duration: 0.3), value: state.updater.notice)
    }

    private func isActive(_ s: Screen) -> Bool {
        state.screen == s || (s == .results && state.screen == .cleaning)
    }

    /// While a Quick Clean runs, its row shows how far it got, so it can be found from any page.
    private func badge(for s: Screen) -> String? {
        guard s == .quickClean, state.screen != .quickClean, let run = state.lastQuickRun, run.phase != .done else { return nil }
        return run.phase == .preparing ? "\(run.presetsDone)/\(run.presets.count)" : "\(Int(run.progress * 100))%"
    }
}

private struct NavRow: View {
    var title: String
    var symbol: String
    var active: Bool
    var badge: String?
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 13, weight: .medium)).frame(width: 16)
                Text(title).font(Theme.ui(13, active ? .semibold : .medium))
                Spacer()
                if let badge {
                    Text(badge).font(Theme.ui(10, .semibold)).foregroundStyle(Theme.muted)
                }
            }
            .foregroundStyle(active ? Theme.text : Color(hex: 0xA3A8BC))
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background {
                if active {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(LinearGradient(colors: [Theme.mint.opacity(0.16), Theme.violet.opacity(0.1)], startPoint: .leading, endPoint: .trailing))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.mint.opacity(0.25)))
                } else if hover {
                    RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.03))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

private struct DiskCard: View {
    @Environment(AppState.self) private var state

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(state.disk.name)
                Spacer()
                Text(Fmt.gb(state.disk.total))
            }
            .font(Theme.ui(11)).foregroundStyle(Theme.muted)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(hex: 0x232838))
                    Capsule()
                        .fill(state.disk.usedFraction > 0.9
                              ? LinearGradient(colors: [Theme.amber, Theme.coral], startPoint: .leading, endPoint: .trailing)
                              : Theme.accent)
                        .frame(width: g.size.width * state.disk.usedFraction)
                }
            }
            .frame(height: 6)
            HStack(spacing: 4) {
                Text(Fmt.gb(state.disk.free)).font(Theme.ui(12, .medium))
                Text("free").font(Theme.ui(12)).foregroundStyle(Theme.muted)
            }
        }
        .card(padding: 12, fill: Color(hex: 0x151824), radius: 10)
        .animation(.spring(response: 0.8), value: state.disk)
    }
}
