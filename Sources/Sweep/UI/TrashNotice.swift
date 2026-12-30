import SwiftUI

/// Says that cleaned items still sit in the Trash, so their space isn't back yet, and frees it.
/// Shows nothing while the Trash is empty.
struct TrashNotice: View {
    @Environment(AppState.self) private var state

    var body: some View {
        let t = state.trash
        if t.count > 0 {
            HStack(spacing: 12) {
                IconBox(symbol: "trash", color: Theme.amber)
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.size.map { "\(Fmt.gb($0)) is still in the Trash" }
                         ?? (t.count == 1 ? "1 item is still in the Trash" : "\(t.count) items are still in the Trash"))
                        .font(Theme.ui(13, .semibold))
                    Text("Cleanups move things there so you can put them back. The space comes back when the Trash is emptied.")
                        .font(Theme.ui(11)).foregroundStyle(Color(hex: 0xA3A8BC))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if t.ours > 0 {
                    GhostButton(title: "Free \(Fmt.gb(t.ours))", height: 30) { state.freeSweepTrash() }
                        .help("Deletes only what Sweep's cleanups moved to the Trash")
                }
                GhostButton(title: state.fullDiskAccess ? "Empty Trash…" : "Open Trash", height: 30) { state.emptyTrash() }
                    .help(state.fullDiskAccess ? "Deletes everything in the Trash for good" : "Empty it in Finder with ⇧⌘⌫")
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.amber.opacity(0.07)))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.amber.opacity(0.28)))
        }
    }
}
