import AppKit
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
                        if h.contains(where: { $0.mode == .trash }) { TrashNotice().rise(0.08) }
                        HStack(alignment: .top, spacing: 16) {
                            FreeSpaceChart(entries: h, freeNow: state.disk.free).rise(0.1)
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
        .onAppear {
            state.refreshDisk()
            state.refreshTrash()
        }
    }

    // MARK: Stats

    private func stats(_ h: [HistoryEntry]) -> some View {
        let total = h.reduce(Int64(0)) { $0 + $1.cleaned }
        let toTrash = h.filter { $0.mode == .trash }.reduce(Int64(0)) { $0 + $1.cleaned }
        let t = state.trash
        return HStack(spacing: 12) {
            stat("Cleaned in total", Fmt.gb(total),
                 note: toTrash == 0 ? "Deleted for good" : toTrash == total ? "Moved to the Trash" : "\(Fmt.gb(toTrash)) of it moved to the Trash",
                 highlight: true, delay: 0)
            stat("Cleanups", "\(h.count)", note: h.last.map { "Since \(Fmt.day($0.date))" } ?? "", delay: 0.05)
            stat("In the Trash now", t.count == 0 ? "Empty" : t.size.map(Fmt.gb) ?? Fmt.items(t.count),
                 note: t.count == 0 ? "Nothing takes up space there" : "Still takes up space", warn: t.count > 0, delay: 0.1)
            stat("Free now", Fmt.gb(state.disk.free), note: "of \(Fmt.gb(state.disk.total))", delay: 0.15)
        }
    }

    private func stat(_ label: String, _ value: String, note: String, highlight: Bool = false, warn: Bool = false, delay: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(Theme.ui(11)).foregroundStyle(Color(hex: 0xA3A8BC))
            Text(value).font(Theme.number(28)).tracking(-0.5).lineLimit(1).minimumScaleFactor(0.7)
            Text(note).font(Theme.ui(11)).foregroundStyle(warn ? Theme.amber : Theme.muted).lineLimit(1)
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
                Text("CLEANED").frame(width: 90, alignment: .trailing)
                Text("FREE AFTER").frame(width: 110, alignment: .trailing)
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
                            Text(e.scope).font(Theme.ui(12)).lineLimit(1).padding(.trailing, 16).frame(maxWidth: .infinity, alignment: .leading)
                            Text("\(e.okCount)").font(Theme.ui(12)).frame(width: 70, alignment: .leading)
                            ModePill(mode: e.mode).frame(width: 100, alignment: .leading)
                            Text(Fmt.gb(e.cleaned)).font(Theme.number(14)).frame(width: 90, alignment: .trailing)
                            Text(Fmt.gb(e.freeAfter)).font(Theme.ui(12)).foregroundStyle(Color(hex: 0xA3A8BC)).frame(width: 110, alignment: .trailing)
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
