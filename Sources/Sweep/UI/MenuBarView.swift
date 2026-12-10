import SwiftUI

struct MenuBarView: View {
    @Environment(AppState.self) private var state
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let d = state.disk
        VStack(alignment: .leading, spacing: 14) {
            header
            diskCard(d)
            if let version = state.updater.notice {
                UpdateNotice(version: version) { state.updater.showSheet = true; open() }
            }
            facts
            Spacer(minLength: 0)
            actions
        }
        .padding(16)
        .frame(width: 360, height: 500)
        .background(LinearGradient(colors: [Color(hex: 0x18162C, alpha: 0.97), Color(hex: 0x0C0D13, alpha: 0.98)],
                                   startPoint: .top, endPoint: .bottom))
        .foregroundStyle(Theme.text)
        .focusEffectDisabled()
        .preferredColorScheme(.dark)
        .onAppear {
            state.refreshDisk()
            state.refreshTrashSize()
            if state.presetEstimates.isEmpty { state.estimatePresets() }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            LogoMark(size: 20)
            Text("Sweep").font(Theme.display(15, .bold))
            Spacer()
            iconButton("slider.horizontal.3", help: "Settings") { state.screen = .settings; open() }
            iconButton("power", help: "Quit Sweep") { NSApp.terminate(nil) }
        }
    }

    private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(Color(hex: 0xA3A8BC))
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0x1C2030)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func diskCard(_ d: Disk.Info) -> some View {
        let low = d.free < Int64(Prefs.lowDiskGB) * 1_000_000_000
        let (pill, color): (String, Color) = low ? ("Low on space", Theme.coral)
            : d.usedFraction > 0.9 ? ("Almost full", Theme.amber) : ("All good", Theme.mint)
        return HStack(spacing: 16) {
            MiniRing(usedFraction: d.usedFraction, hot: low || d.usedFraction > 0.9)
                .frame(width: 104, height: 104)
            VStack(alignment: .leading, spacing: 4) {
                Text(Fmt.gb(d.free)).font(Theme.number(28)).tracking(-0.5)
                Text("free of \(Fmt.gb(d.total))").font(Theme.ui(12)).foregroundStyle(Color(hex: 0xA3A8BC))
                Text(pill).font(Theme.ui(10, .semibold))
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
    }

    private var facts: some View {
        let last = state.history.first
        return VStack(spacing: 2) {
            fact("Last cleanup", last.map { "\(Fmt.ago($0.date)) · \(Fmt.gb($0.cleaned))" } ?? "Never")
            fact("Trash", state.trashSize.map(Fmt.gb) ?? (state.fullDiskAccess ? "…" : "—"))
            fact("Warn below", "\(Prefs.lowDiskGB) GB", last: true)
        }
    }

    private func fact(_ label: String, _ value: String, last: Bool = false) -> some View {
        HStack {
            Text(label).foregroundStyle(Color(hex: 0xA3A8BC))
            Spacer()
            Text(value).fontWeight(.semibold)
        }
        .font(Theme.ui(12))
        .padding(.horizontal, 4).padding(.vertical, 8)
        .overlay(alignment: .bottom) { if !last { Rectangle().fill(Color(hex: 0x1F2334)).frame(height: 1) } }
    }

    @ViewBuilder private var actions: some View {
        VStack(spacing: 8) {
            if let run = state.cleaning, run.phase != .done {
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
                    open()
                }
                .disabled(state.quickPresets.isEmpty)
                .opacity(state.quickPresets.isEmpty ? 0.5 : 1)
            }
            HStack(spacing: 8) {
                outlineButton("Smart Scan", symbol: "magnifyingglass") { state.startScan(); open() }
                outlineButton("Open Sweep") { open() }
            }
        }
    }

    private func outlineButton(_ title: String, symbol: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.system(size: 11, weight: .bold)) }
                Text(title).font(Theme.ui(12))
            }
            .frame(maxWidth: .infinity).frame(height: 36)
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(hex: 0x2A2F42)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func open() {
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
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
