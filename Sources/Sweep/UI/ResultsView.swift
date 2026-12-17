import SwiftUI

struct ResultsView: View {
    @Environment(AppState.self) private var state
    @State private var category: CategoryID?
    @State private var riskFilter: Risk? = nil

    var body: some View {
        @Bindable var state = state
        VStack(spacing: 0) {
            ScreenHeader(title: "Scan results",
                         subtitle: state.items.isEmpty ? "No scan yet" : "\(Fmt.gb(state.foundTotal)) found · \(Fmt.duration(state.scanDuration ?? 0))") {
                Segmented(options: [(nil, "All"), (Risk.safe, "Safe"), (Risk.review, "Review"), (Risk.caution, "Caution")], selection: $riskFilter)
            }
            if state.items.isEmpty && !state.scanning {
                empty
            } else {
                GeometryReader { g in
                    HStack(spacing: 0) {
                        // Grows with the window so long category names fit: 28% of the width, 268–360 pt.
                        categoryNav.frame(width: min(max(g.size.width * 0.28, 268), 360))
                        itemList
                    }
                }
                footer
            }
        }
        .onAppear {
            if let c = state.resultsCategory {
                category = c
                state.resultsCategory = nil
            } else if category == nil {
                category = state.categoriesWithItems.first
            }
        }
        .onChange(of: state.categoriesWithItems) { _, cats in
            if category == nil || !cats.contains(category!) { category = cats.first }
        }
    }

    private var empty: some View {
        VStack(spacing: 14) {
            Image(systemName: "sparkle.magnifyingglass").font(.system(size: 42)).foregroundStyle(Theme.accent)
            Text("Nothing to review yet").font(Theme.ui(16, .semibold))
            Text("Run a Smart Scan to see what can be cleaned.").font(Theme.ui(13)).foregroundStyle(Theme.muted)
            GradientButton(title: "Run Smart Scan", symbol: "magnifyingglass", pulse: true) { state.startScan() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var categoryNav: some View {
        ScrollView {
            VStack(spacing: 2) {
                ForEach(state.categoriesWithItems) { c in
                    let list = state.items(in: c)
                    let total = list.reduce(0) { $0 + $1.size }
                    Button { withAnimation(.easeOut(duration: 0.15)) { category = c } } label: {
                        HStack(spacing: 10) {
                            RoundedRectangle(cornerRadius: 2).fill(c.color).frame(width: 8, height: 8)
                            Text(c.title).font(Theme.ui(13, category == c ? .semibold : .medium)).lineLimit(1)
                            Spacer(minLength: 4)
                            Text(Fmt.gb(total)).font(Theme.number(12, .semibold))
                        }
                        .padding(.horizontal, 10).frame(height: 34)
                        .background(RoundedRectangle(cornerRadius: 8).fill(category == c ? Theme.cardHi : .clear))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(category == c ? Color(hex: 0x2C3248) : .clear))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if state.scanning {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Still scanning…").font(Theme.ui(12)).foregroundStyle(Theme.muted)
                    }
                    .padding(.top, 8)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 12)
        }
        .scrollIndicators(.never)
        .overlay(alignment: .trailing) { Rectangle().fill(Theme.line).frame(width: 1) }
    }

    private var itemList: some View {
        let c = category ?? state.categoriesWithItems.first
        let list = c.map { state.items(in: $0) }?.filter { riskFilter == nil || $0.risk == riskFilter } ?? []
        return VStack(alignment: .leading, spacing: 10) {
            if let c {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.title).font(Theme.ui(15, .semibold))
                        Text(c.hint).font(Theme.ui(12)).foregroundStyle(Theme.muted)
                    }
                    Spacer()
                    GhostButton(title: "Select all safe", height: 28, padding: 10, radius: 7) { state.selectSafe(in: c) }
                }
                HStack(spacing: 12) {
                    Spacer().frame(width: 28)
                    Text("ITEM").frame(maxWidth: .infinity, alignment: .leading)
                    Text("LAST USED").frame(width: 96, alignment: .leading)
                    Text("RISK").frame(width: 84, alignment: .leading)
                        .help(Risk.allCases.map(\.explanation).joined(separator: "\n\n"))
                    Text("SIZE").frame(width: 72, alignment: .trailing)
                }
                .font(Theme.ui(10)).tracking(1).foregroundStyle(Theme.muted)
                .padding(.horizontal, 12)
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { i, item in
                            ItemRow(item: item, on: state.selection.contains(item.id)) { state.toggle(item) }
                                .rise(min(Double(i) * 0.05, 0.5))
                        }
                        if list.isEmpty {
                            Text("Nothing here for this filter.").font(Theme.ui(12)).foregroundStyle(Theme.muted).padding(.top, 30)
                        }
                    }
                    .padding(.bottom, 12)
                }
                .scrollIndicators(.never)
                .id(c)
            }
        }
        .padding(.horizontal, 20).padding(.top, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var footer: some View {
        @Bindable var state = state
        return HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Selected · \(state.selectedItems.count) items").font(Theme.ui(11)).foregroundStyle(Theme.muted)
                CountingBytes(value: Double(state.selectedTotal), font: Theme.number(22))
                    .tracking(-0.5)
                    .animation(.easeOut(duration: 0.4), value: state.selectedTotal)
            }
            Spacer()
            Segmented(options: [(DeleteMode.trash, "Move to Trash"), (DeleteMode.permanent, "Delete permanently")], selection: $state.deleteMode)
            GradientButton(title: "Clean \(Fmt.gb(state.selectedTotal))", trailingSymbol: "arrow.right", pulse: state.selectedTotal > 0, padding: 20, pulseSpread: 8) {
                state.showConfirm = true
            }
            .disabled(state.selectedItems.isEmpty || state.scanning)
            .opacity(state.selectedItems.isEmpty || state.scanning ? 0.5 : 1)
        }
        .padding(.horizontal, 24)
        .frame(height: 64)
        .background(LinearGradient(colors: [Color(hex: 0x0E1018), Color(hex: 0x11131C)], startPoint: .top, endPoint: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
    }
}

struct ItemRow: View {
    var item: CleanupItem
    var on: Bool
    var toggle: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 12) {
                CheckBox(on: on, disabled: item.isBlocked, size: 18).frame(width: 28, alignment: .leading)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(item.title).font(Theme.ui(13, .semibold)).lineLimit(1)
                        if let b = item.blockedReason { Chip(text: b) }
                        if let w = item.warning { Chip(text: w) }
                        if item.preset != nil && item.isSkipped {
                            Chip(text: "Left alone", color: Theme.muted)
                                .help("Unticked on Quick Clean's page, so it isn't selected here either")
                        }
                    }
                    Text(item.note).font(Theme.ui(11)).foregroundStyle(Theme.muted).lineLimit(1)
                    Text(item.location).font(Theme.mono(10)).foregroundStyle(Theme.dim)
                        .lineLimit(1).truncationMode(.tail)
                        .help(item.location)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(item.blockedReason == "Running" ? "running" : Fmt.ago(item.lastUsed))
                    .font(Theme.ui(12)).foregroundStyle(Color(hex: 0xA3A8BC)).frame(width: 96, alignment: .leading)
                RiskPill(risk: item.risk).frame(width: 84, alignment: .leading)
                Text(Fmt.gb(item.size)).font(Theme.number(15)).frame(width: 72, alignment: .trailing)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 10).fill(
                on ? AnyShapeStyle(LinearGradient(colors: [Theme.mint.opacity(0.07), Theme.violet.opacity(0.04)], startPoint: .leading, endPoint: .trailing))
                   : AnyShapeStyle(hover ? Color(hex: 0x171B28) : Theme.card)))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(on ? Theme.mint.opacity(0.22) : Color(hex: 0x20243A)))
            .contentShape(Rectangle())
            .opacity(item.isBlocked ? 0.7 : 1)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .contextMenu {
            Button("Reveal in Finder") { reveal() }
            Button("Copy path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(FS.expand(item.location), forType: .string)
            }
        }
        .animation(.easeOut(duration: 0.15), value: on)
    }

    private func reveal() {
        let paths: [String]
        switch item.action {
        case .paths(let p), .contents(let p): paths = p
        case .commands: paths = [FS.expand(item.location)]
        }
        let urls = paths.filter(FS.exists).map { URL(fileURLWithPath: $0) }
        if !urls.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(urls) }
    }
}

struct ConfirmOverlay: View {
    @Environment(AppState.self) private var state
    @State private var shown = false

    var body: some View {
        let items = state.selectedItems
        let total = items.reduce(0) { $0 + $1.size }
        let byCat = Dictionary(grouping: items, by: \.category)
            .map { ($0.key, $0.value.reduce(Int64(0)) { $0 + $1.size }) }
            .sorted { $0.1 > $1.1 }
        let quitApps = Set(items.flatMap(\.quitBundleIDs)).compactMap { Apps.name(bundleID: $0) }
        let risky = items.filter { $0.risk != .safe }.count
        // Warnings other than "app is running", which the quit check above already covers.
        let busy = Array(Set(items.compactMap(\.warning).filter { w in !quitApps.contains { w.hasPrefix($0) } })).sorted()

        ZStack {
            Color(hex: 0x06070B, alpha: 0.62).ignoresSafeArea().onTapGesture { state.showConfirm = false }
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12).fill(LinearGradient(colors: [Theme.mint.opacity(0.25), Theme.violet.opacity(0.25)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        Image(systemName: "trash").font(.system(size: 20, weight: .light)).foregroundStyle(Theme.mint)
                    }
                    .frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Clean \(Fmt.gb(total))?").font(Theme.display(22, .bold))
                        Text("\(items.count) items in \(byCat.count) categories" + (risky > 0 ? " · \(risky) need a closer look" : " · all marked safe"))
                            .font(Theme.ui(12)).foregroundStyle(Color(hex: 0xA3A8BC))
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    GeometryReader { g in
                        HStack(spacing: 2) {
                            ForEach(Array(byCat.enumerated()), id: \.offset) { i, e in
                                Rectangle().fill(e.0.color)
                                    .frame(width: max(3, (g.size.width - CGFloat(byCat.count * 2)) * CGFloat(Double(e.1) / Double(max(total, 1)))))
                                    .scaleEffect(x: shown ? 1 : 0, anchor: .leading)
                                    .animation(.timingCurve(0.16, 1, 0.3, 1, duration: 0.8).delay(0.1 + Double(i) * 0.08), value: shown)
                            }
                        }
                    }
                    .frame(height: 10)
                    .clipShape(Capsule())
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 18), GridItem(.flexible())], alignment: .leading, spacing: 6) {
                        ForEach(byCat, id: \.0) { c, size in
                            HStack(spacing: 8) {
                                RoundedRectangle(cornerRadius: 2).fill(c.color).frame(width: 8, height: 8)
                                Text(c.title).lineLimit(1)
                                Spacer()
                                Text(Fmt.gb(size)).fontWeight(.semibold)
                            }
                            .font(Theme.ui(12))
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("PRE-FLIGHT CHECKS").font(Theme.ui(11)).tracking(1).foregroundStyle(Theme.muted)
                    if !quitApps.isEmpty {
                        Check(symbol: "exclamationmark.triangle", color: Theme.amber,
                              text: "\(quitApps.joined(separator: ", ")) \(quitApps.count == 1 ? "is" : "are") running. Sweep will quit \(quitApps.count == 1 ? "it" : "them") before clearing \(quitApps.count == 1 ? "its" : "their") cache.", warn: true)
                    }
                    if !busy.isEmpty {
                        Check(symbol: "exclamationmark.triangle", color: Theme.amber, text: busy.joined(separator: " · "), warn: true)
                    } else {
                        Check(symbol: "checkmark", color: Theme.mint, text: "The tools that own these files are idle. Safe to delete.")
                    }
                    if risky > 0 {
                        Check(symbol: "exclamationmark.triangle", color: Theme.amber, text: "\(risky) selected \(risky == 1 ? "item is" : "items are") marked Review or Caution.", warn: true)
                    }
                    Check(symbol: "checkmark", color: Theme.mint,
                          text: state.deleteMode == .trash ? "Goes to the Trash. Recoverable until you empty it." : "Deleted permanently. This cannot be undone.")
                }
                HStack(spacing: 10) {
                    Spacer()
                    GhostButton(title: "Cancel", height: 40, fontSize: 13, padding: 16, radius: 10) { state.showConfirm = false }
                    GradientButton(title: "Clean \(Fmt.gb(total))", padding: 20) { state.cleanSelected() }
                }
            }
            .padding(24)
            .frame(width: 540)
            .background(RoundedRectangle(cornerRadius: 16).fill(Color(hex: 0x131622)))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color(hex: 0x2A2F45)))
            .background(RoundedRectangle(cornerRadius: 16).stroke(Theme.violet.opacity(0.08), lineWidth: 2).padding(-1))
            .shadow(color: .black.opacity(0.55), radius: 40, y: 30)
            .scaleEffect(shown ? 1 : 0.96).offset(y: shown ? 0 : 14).opacity(shown ? 1 : 0)
        }
        .onAppear { withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { shown = true } }
    }

    private struct Check: View {
        var symbol: String
        var color: Color
        var text: String
        var warn = false
        var body: some View {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(color).frame(width: 16)
                Text(text).font(Theme.ui(12))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 10).fill(warn ? Theme.amber.opacity(0.08) : Color(hex: 0x171B28)))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(warn ? Theme.amber.opacity(0.28) : Color(hex: 0x252A3D)))
        }
    }
}
