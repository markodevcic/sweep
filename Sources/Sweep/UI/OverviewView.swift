import SwiftUI

struct OverviewView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: "Disk overview", subtitle: "\(state.disk.name) · \(state.disk.format) · \(Fmt.gb(state.disk.total))") {
                Text(state.lastScan.map { "Last scan: \(Fmt.ago($0))" } ?? "Last scan: never")
                    .font(Theme.ui(12)).foregroundStyle(Theme.muted)
            }
            ScrollView {
                VStack(spacing: 16) {
                    HStack(alignment: .top, spacing: 16) {
                        ringCard.frame(width: 380)
                        usageCard
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    if state.disk.usedFraction > 0.9 { TrashNotice().rise(0.15) }
                    QuickCleanCard().rise(0.2)
                }
                .padding(.horizontal, 24)
                .padding(.top, 18).padding(.bottom, 22)
            }
        }
        .onAppear {
            state.refreshDisk()
            state.refreshTrash()
            if state.usage.isEmpty { state.loadUsage() }
            state.refreshQuickEstimate()
        }
    }

    private var ringCard: some View {
        let d = state.disk
        let hot = d.usedFraction > 0.9
        return VStack(spacing: 14) {
            ZStack {
                DiskRing(usedFraction: d.usedFraction)
                VStack(spacing: 4) {
                    Text(Fmt.gb(d.free)).font(Theme.number(40)).tracking(-1).contentTransition(.numericText())
                    Text("free of \(Fmt.gb(d.total))").font(Theme.ui(12)).foregroundStyle(Theme.muted)
                    Text(hot ? "Disk full · \(Int(d.usedFraction * 100))%" : "\(Int(d.usedFraction * 100))% used")
                        .font(Theme.ui(11, .semibold))
                        .foregroundStyle(hot ? Color(hex: 0xFFB4BC) : Theme.riskColor(.safe))
                        .padding(.horizontal, 9).padding(.vertical, 3)
                        .background(Capsule().fill(hot ? Theme.coral.opacity(0.14) : Theme.mint.opacity(0.12)))
                        .overlay(Capsule().strokeBorder(hot ? Theme.coral.opacity(0.35) : Theme.mint.opacity(0.3)))
                        .padding(.top, 8)
                }
            }
            GradientButton(title: state.scanning ? "Scanning…" : "Run Smart Scan", symbol: "magnifyingglass", height: 42, pulse: true, fullWidth: true, fontSize: 14) {
                if state.scanning { state.screen = .scan } else { state.startScan() }
            }
            Text("Read-only. Nothing is deleted without your OK.").font(Theme.ui(11)).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 22).padding(.vertical, 18)
        .background(RoundedRectangle(cornerRadius: 14).fill(
            EllipticalGradient(stops: [.init(color: Color(hex: 0x1A1530), location: 0), .init(color: Theme.card, location: 0.6)],
                               center: .top, startRadiusFraction: 0, endRadiusFraction: 1)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border))
        .rise()
    }

    private var usageCard: some View {
        let maxSize = Double(state.usage.first?.size ?? 1)
        let colors: [Color] = [Theme.violet, Theme.mint, Theme.blue, Theme.amber, Theme.blue, Theme.blue, Color(hex: 0xA3A8BC), Color(hex: 0xA3A8BC)]
        let total = state.usage.reduce(Int64(0)) { $0 + $1.size }
        return VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .firstTextBaseline) {
                Text("What's using space").font(Theme.ui(13, .semibold))
                Spacer()
                Text(state.usageLoading ? "measuring home folder…" : "home folder · \(Fmt.gb(total))")
                    .font(Theme.ui(11)).foregroundStyle(Theme.muted)
            }
            if state.usage.isEmpty {
                ForEach(0..<8, id: \.self) { _ in ShimmerRow() }
            }
            ForEach(Array(state.usage.enumerated()), id: \.element.id) { i, row in
                HStack(spacing: 12) {
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 2).fill(colors[i % colors.count]).frame(width: 8, height: 8)
                        Text(row.name).font(Theme.ui(12)).lineLimit(1)
                    }
                    .frame(width: 150, alignment: .leading)
                    GrowBar(fraction: Double(row.size) / maxSize, color: colors[i % colors.count], delay: 0.1 + Double(i) * 0.06)
                    Text(Fmt.gb(row.size)).font(Theme.number(13, .semibold)).frame(width: 64, alignment: .trailing)
                }
                .frame(height: 18)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 20).padding(.vertical, 16)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border))
        .rise(0.1)
    }
}

struct ShimmerRow: View {
    @State private var phase = false
    var body: some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(Color(hex: 0x1C2030))
            .overlay(
                LinearGradient(colors: [.clear, .white.opacity(0.06), .clear], startPoint: .leading, endPoint: .trailing)
                    .offset(x: phase ? 300 : -300)
            )
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .frame(height: 14)
            .onAppear { withAnimation(.linear(duration: 1.3).repeatForever(autoreverses: false)) { phase = true } }
    }
}

struct QuickCleanCard: View {
    @Environment(AppState.self) private var state

    var body: some View {
        @Bindable var state = state
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9).fill(LinearGradient(colors: [Theme.mint.opacity(0.25), Theme.violet.opacity(0.25)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    BoltIcon()
                }
                .frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Quick Clean").font(Theme.ui(14, .semibold))
                    Text("Pick presets and clean in one click, no full scan. Only safe items, always rebuilt on demand.")
                        .font(Theme.ui(11)).foregroundStyle(Theme.muted)
                }
                Spacer()
                Button("Presets and schedule") { state.screen = .quickClean }
                    .buttonStyle(.plain).font(Theme.ui(12)).foregroundStyle(Theme.mint)
                GradientButton(title: "Quick Clean · " + (state.quickEstimate.map(Fmt.gb) ?? "…"), height: 36, radius: 9, padding: 16) {
                    state.quickCleanInWindow()
                }
                .disabled(state.quickPresets.isEmpty)
                .opacity(state.quickPresets.isEmpty ? 0.5 : 1)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(Preset.allCases) { p in
                    PresetCard(preset: p, on: state.quickPresets.contains(p), size: state.presetSize(p)) {
                        if state.quickPresets.contains(p) { state.quickPresets.remove(p) } else { state.quickPresets.insert(p) }
                    }
                }
            }
        }
        .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 16)
        .background(RoundedRectangle(cornerRadius: 14).fill(LinearGradient(colors: [Color(hex: 0x13162A), Color(hex: 0x121520)], startPoint: .top, endPoint: .bottom)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color(hex: 0x262B44)))
    }
}

struct PresetCard: View {
    var preset: Preset
    var on: Bool
    var size: Int64?
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                CheckBox(on: on)
                VStack(alignment: .leading, spacing: 2) {
                    Text(preset.title).font(Theme.ui(12, .semibold)).lineLimit(1)
                    Text(preset.subtitle).font(Theme.ui(10)).foregroundStyle(Theme.muted).lineLimit(1)
                }
                Spacer(minLength: 4)
                Group {
                    if let size { Text(Fmt.gb(size)).font(Theme.number(13)) } else { ProgressView().controlSize(.mini) }
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 10).fill(
                on ? AnyShapeStyle(LinearGradient(colors: [Theme.mint.opacity(0.10), Theme.violet.opacity(0.06)], startPoint: .leading, endPoint: .trailing))
                   : AnyShapeStyle(Color(hex: hover ? 0x1A1E2D : 0x161A27))))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(on ? Theme.mint.opacity(0.35) : Color(hex: 0x232838)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.2), value: on)
    }
}

/// Bolt that twitches every three seconds: 0 → -12° → 10° → 0, then rests.
struct BoltIcon: View {
    var body: some View {
        TimelineView(.animation) { t in
            let p = t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3) / 3
            let angle: Double = p < 0.2 ? -12 * (p / 0.2) : p < 0.4 ? -12 + 22 * ((p - 0.2) / 0.2) : p < 0.6 ? 10 - 10 * ((p - 0.4) / 0.2) : 0
            Image(systemName: "bolt").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.mint)
                .rotationEffect(.degrees(angle))
        }
    }
}
