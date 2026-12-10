import AppKit
import Charts
import SwiftUI
import UniformTypeIdentifiers

struct HistoryView: View {
    @Environment(AppState.self) private var state
    @State private var expanded: UUID?

    var body: some View {
        let h = state.history
        VStack(spacing: 0) {
            ScreenHeader(title: "History", subtitle: "Every cleanup and a log of each item") {
                GhostButton(title: "Export log", height: 30) { export() }
                    .disabled(h.isEmpty).opacity(h.isEmpty ? 0.5 : 1)
            }
            if h.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "clock.arrow.circlepath").font(.system(size: 36)).foregroundStyle(Theme.accent)
                    Text("No cleanups yet").font(Theme.ui(15, .semibold))
                    Text("Every cleanup is logged here with what was removed.").font(Theme.ui(12)).foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 16) {
                        stats(h)
                        HStack(alignment: .top, spacing: 16) {
                            FreeSpaceChart(entries: h).rise(0.1)
                            largest(h).frame(width: 360).rise(0.15)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        cleanups(h).rise(0.2)
                    }
                    .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 24)
                }
                .scrollIndicators(.never)
            }
        }
    }

    // MARK: Stats

    private func stats(_ h: [HistoryEntry]) -> some View {
        let total = h.reduce(Int64(0)) { $0 + $1.cleaned }
        let biggest = h.flatMap(\.lines).filter(\.ok).max { $0.size < $1.size }
        return HStack(spacing: 12) {
            stat("Total freed", highlight: true, delay: 0) {
                Text(Fmt.gb(total)).font(Theme.number(28)).tracking(-0.5)
            }
            stat("Cleanups", delay: 0.05) { Text("\(h.count)").font(Theme.number(28)) }
            stat("Free now", delay: 0.1) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Fmt.gb(state.disk.free)).font(Theme.number(28))
                    Text("+" + Fmt.gb(total)).font(Theme.ui(13, .semibold)).foregroundStyle(Theme.riskColor(.safe))
                }
            }
            stat("Largest item", delay: 0.15) {
                Text(biggest.map { "\($0.title) · \(Fmt.gb($0.size))" } ?? "—")
                    .font(Theme.number(18)).lineLimit(1).minimumScaleFactor(0.75).truncationMode(.tail)
                    .padding(.top, 6)
            }
        }
    }

    private func stat<V: View>(_ label: String, highlight: Bool = false, delay: Double, @ViewBuilder value: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(Theme.ui(11)).foregroundStyle(Color(hex: 0xA3A8BC))
            value()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 16).padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 12).fill(highlight
            ? AnyShapeStyle(LinearGradient(colors: [Theme.mint.opacity(0.12), Theme.violet.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing))
            : AnyShapeStyle(Theme.card)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(highlight ? Theme.mint.opacity(0.3) : Theme.border))
        .rise(delay)
    }

    // MARK: Tables

    private func largest(_ h: [HistoryEntry]) -> some View {
        let rows = h.flatMap(\.lines).filter(\.ok).sorted { $0.size > $1.size }.prefix(6)
        return TableCard(title: "Largest deleted items") {
            TableRow {
                Text("ITEM").frame(maxWidth: .infinity, alignment: .leading)
                Text("SIZE").frame(width: 80, alignment: .trailing)
            }
            .tableHeader()
            ForEach(Array(rows.enumerated()), id: \.offset) { i, l in
                TableRow(last: i == rows.count - 1) {
                    Text(l.title).font(Theme.ui(12, .medium)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    Text(Fmt.gb(l.size)).font(Theme.ui(12, .semibold)).frame(width: 80, alignment: .trailing)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func cleanups(_ h: [HistoryEntry]) -> some View {
        TableCard(title: "Cleanups") {
            TableRow {
                Text("DATE").frame(width: 150, alignment: .leading)
                Text("SCOPE").frame(maxWidth: .infinity, alignment: .leading)
                Text("ITEMS").frame(width: 70, alignment: .leading)
                Text("MODE").frame(width: 100, alignment: .leading)
                Text("FREED").frame(width: 110, alignment: .trailing)
            }
            .tableHeader()
            ForEach(Array(h.enumerated()), id: \.element.id) { i, e in
                VStack(spacing: 0) {
                    Button {
                        withAnimation(.spring(response: 0.35)) { expanded = expanded == e.id ? nil : e.id }
                    } label: {
                        TableRow(last: i == h.count - 1 && expanded != e.id) {
                            HStack(spacing: 6) {
                                Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.dim)
                                    .rotationEffect(.degrees(expanded == e.id ? 90 : 0))
                                Text(Fmt.day(e.date)).font(Theme.ui(12, .medium))
                            }
                            .frame(width: 150, alignment: .leading)
                            Text(e.scope).font(Theme.ui(12)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                            Text("\(e.okCount)").font(Theme.ui(12)).frame(width: 70, alignment: .leading)
                            ModePill(mode: e.mode).frame(width: 100, alignment: .leading)
                            Text(Fmt.gb(e.cleaned)).font(Theme.number(14)).frame(width: 110, alignment: .trailing)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if expanded == e.id {
                        VStack(spacing: 5) {
                            ForEach(Array(e.lines.enumerated()), id: \.offset) { _, l in
                                HStack(spacing: 10) {
                                    Image(systemName: l.ok ? "checkmark" : "xmark").font(.system(size: 9, weight: .black))
                                        .foregroundStyle(l.ok ? Theme.mint : Theme.coral).frame(width: 14)
                                    RoundedRectangle(cornerRadius: 2).fill(l.category.color).frame(width: 6, height: 6)
                                    Text(l.title).lineLimit(1)
                                    if let err = l.error { Text(err).foregroundStyle(l.ok ? Theme.amber : Theme.coral).lineLimit(1) }
                                    Spacer()
                                    Text(Fmt.gb(l.size)).foregroundStyle(Theme.muted)
                                }
                                .font(Theme.ui(11))
                            }
                        }
                        .padding(.leading, 34).padding(.trailing, 12).padding(.vertical, 10)
                        .overlay(alignment: .bottom) { if i < h.count - 1 { Rectangle().fill(Color(hex: 0x1F2334)).frame(height: 1) } }
                        .transition(.opacity)
                    }
                }
            }
        }
    }

    private func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Sweep history.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? FileManager.default.removeItem(at: url)
        try? FileManager.default.copyItem(at: HistoryStore.url, to: url)
    }
}

private struct ModePill: View {
    var mode: DeleteMode
    var body: some View {
        Text(mode == .trash ? "Trash" : "Permanent")
            .font(Theme.ui(11, .semibold))
            .foregroundStyle(mode == .trash ? Theme.riskColor(.safe) : Color(hex: 0xFFD38A))
            .padding(.horizontal, 8).padding(.vertical, 2)
            .background(Capsule().fill(mode == .trash ? Theme.mint.opacity(0.12) : Theme.amber.opacity(0.12)))
    }
}

/// Card with a title and table-like rows, as in the design's `.t` tables.
private struct TableCard<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Theme.ui(13, .semibold)).padding(.horizontal, 12).padding(.top, 4).padding(.bottom, 6)
            VStack(spacing: 0) { content }
        }
        .padding(.top, 12).padding(.horizontal, 6).padding(.bottom, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border))
    }
}

private struct TableRow<Content: View>: View {
    var last = false
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 0) { content }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .overlay(alignment: .bottom) { if !last { Rectangle().fill(Color(hex: 0x1F2334)).frame(height: 1) } }
    }
}

private extension View {
    func tableHeader() -> some View {
        font(Theme.ui(10, .semibold)).tracking(1).foregroundStyle(Theme.muted)
    }
}

/// Free space before the first cleanup and after each one. Each step is a flat
/// segment with its label underneath, like the design.
private struct FreeSpaceChart: View {
    var entries: [HistoryEntry]
    @State private var reveal: CGFloat = 0

    struct Step: Identifiable {
        let id: Int
        let label: String
        let gb: Double
    }

    struct Vertex: Identifiable {
        let id: Int
        let x: Double
        let gb: Double
    }

    var body: some View {
        let chron = Array(entries.suffix(8).reversed())
        let steps = [Step(id: 0, label: "Before", gb: Double(chron.first?.freeBefore ?? 0) / 1e9)]
            + chron.enumerated().map { i, e in
                Step(id: i + 1, label: chron.count <= 6 ? "Cleanup \(Character(UnicodeScalar(65 + i)!))" : Fmt.day(e.date),
                     gb: Double(e.freeAfter) / 1e9)
            }
        // Two vertices per step, so the rise between steps is a short slope.
        let vertices = steps.flatMap { s in
            [Vertex(id: s.id * 2, x: Double(s.id) + 0.06, gb: s.gb), Vertex(id: s.id * 2 + 1, x: Double(s.id) + 0.97, gb: s.gb)]
        }
        let colors = steps.indices.map { i in i == 0 ? Theme.coral : i == steps.count - 1 ? Theme.violet : Theme.mint }
        let top = max(steps.map(\.gb).max() ?? 1, 1)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Free space").font(Theme.ui(13, .semibold))
                Spacer()
                Text(Fmt.day(chron.last?.date ?? Date())).font(Theme.ui(11)).foregroundStyle(Theme.muted)
            }
            Chart {
                ForEach(vertices) { v in
                    AreaMark(x: .value("Step", v.x), y: .value("Free", v.gb))
                        .foregroundStyle(LinearGradient(colors: [Theme.mint.opacity(0.35), Theme.mint.opacity(0)], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Step", v.x), y: .value("Free", v.gb))
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                        .foregroundStyle(LinearGradient(stops: [.init(color: Theme.coral, location: 0), .init(color: Theme.mint, location: 0.4),
                                                                .init(color: Theme.violet, location: 1)], startPoint: .leading, endPoint: .trailing))
                }
                ForEach(steps) { s in
                    PointMark(x: .value("Step", Double(s.id) + 0.06), y: .value("Free", s.gb))
                        .symbolSize(80)
                        .foregroundStyle(colors[s.id])
                        .annotation(position: s.gb > top * 0.8 ? .bottomTrailing : .topTrailing, alignment: .leading, spacing: 4) {
                            Text(Fmt.gb(Int64(s.gb * 1e9))).font(Theme.number(12)).foregroundStyle(Theme.text)
                        }
                }
            }
            .chartXScale(domain: 0...Double(steps.count))
            .chartYScale(domain: 0...(top * 1.08))
            .chartYAxis {
                AxisMarks(position: .leading) { v in
                    AxisGridLine().foregroundStyle(Color(hex: 0x1E2232))
                    AxisValueLabel { if let d = v.as(Double.self) { Text("\(Int(d))").font(Theme.ui(10)).foregroundStyle(Theme.muted) } }
                }
            }
            .chartXAxis {
                AxisMarks(values: steps.map { Double($0.id) + 0.5 }) { v in
                    AxisValueLabel {
                        if let x = v.as(Double.self), let s = steps.first(where: { Double($0.id) + 0.5 == x }) {
                            Text(s.label).font(Theme.ui(10)).foregroundStyle(Theme.muted)
                        }
                    }
                }
            }
            .frame(height: 220)
            .mask(alignment: .leading) {
                GeometryReader { g in Rectangle().frame(width: g.size.width * reveal) }
            }
            .onAppear { withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: 1.6)) { reveal = 1 } }
        }
        .padding(.horizontal, 18).padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border))
    }
}
