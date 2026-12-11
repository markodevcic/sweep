import AppKit
import SwiftUI

struct SettingsView: View {
    @Environment(AppState.self) private var state
    @State private var roots = Prefs.projectRoots
    @State private var excluded = Prefs.excluded
    @State private var inactiveDays = Prefs.inactiveDays
    @State private var lowDisk = Prefs.lowDiskGB
    @State private var menuBar = Prefs.menuBarIcon
    @State private var quitApps = Prefs.quitAppsWithoutAsking
    @State private var login = Prefs.launchAtLogin
    @State private var folderInfo: [String: String] = [:]

    var body: some View {
        @Bindable var state = state
        VStack(spacing: 0) {
            ScreenHeader(title: "Settings", subtitle: "") { EmptyView() }
            ScrollView {
                HStack(alignment: .top, spacing: 16) {
                    VStack(spacing: 16) {
                        projectFolders.rise(0)
                        neverTouch.rise(0.05)
                        presets.rise(0.08)
                        fullDiskAccess.rise(0.1)
                    }
                    .frame(maxWidth: .infinity)
                    VStack(spacing: 16) {
                        behaviour.rise(0.05)
                        customRules.rise(0.08)
                        AskClaudeTeaser().rise(0.1)
                        UpdatesCard().rise(0.12)
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 24)
            }
            .scrollIndicators(.never)
        }
        .onAppear {
            state.refreshDisk()
            loadFolderInfo()
        }
    }

    // MARK: Left column

    private var projectFolders: some View {
        SettingsCard {
            cardHeader("Project folders", "Where Sweep looks for build, node_modules, Pods…") {
                GhostButton(title: "+ Add", height: 28, padding: 10, radius: 7) { addFolders(to: \.roots) }
            }
            VStack(spacing: 6) {
                ForEach(roots, id: \.self) { p in
                    FolderRow(path: p, info: folderInfo[p] ?? "") {
                        withAnimation { roots.removeAll { $0 == p } }
                        Prefs.projectRoots = roots
                    }
                }
                if roots.isEmpty {
                    Text("No folders yet. Build output is only found inside these.").font(Theme.ui(11)).foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private var neverTouch: some View {
        SettingsCard {
            cardHeader("Never touch", "Sweep skips these paths and never shows them") {
                GhostButton(title: "+ Add", height: 28, padding: 10, radius: 7) { addFolders(to: \.excluded) }
            }
            WrapLayout(spacing: 6) {
                ForEach(excluded, id: \.self) { p in
                    ExcludedChip(path: p) {
                        withAnimation { excluded.removeAll { $0 == p } }
                        Prefs.excluded = excluded
                    }
                }
            }
        }
    }

    private var presets: some View {
        let total = state.quickEstimate
        return SettingsCard {
            cardHeader("Quick Clean presets", "Run from Overview, the menu bar, with ⌥⌘K or every week") {
                Text(total.map(Fmt.gb) ?? "…").font(Theme.number(15)).contentTransition(.numericText())
            }
            WrapLayout(spacing: 6) {
                ForEach(Preset.allCases) { p in
                    let on = state.quickPresets.contains(p)
                    Button {
                        withAnimation(.easeOut(duration: 0.2)) {
                            if on { state.quickPresets.remove(p) } else { state.quickPresets.insert(p) }
                        }
                    } label: {
                        Text(p.title + (state.presetSize(p).flatMap { $0 > 0 ? " · " + Fmt.gb($0) : nil } ?? ""))
                            .font(Theme.ui(12, .medium))
                            .foregroundStyle(on ? Theme.text : Theme.muted)
                            .padding(.horizontal, 11).frame(height: 28)
                            .background(RoundedRectangle(cornerRadius: 8).fill(on
                                ? AnyShapeStyle(LinearGradient(colors: [Theme.mint.opacity(0.14), Theme.violet.opacity(0.10)], startPoint: .leading, endPoint: .trailing))
                                : AnyShapeStyle(Color.clear)))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(on ? Theme.mint.opacity(0.45) : Color(hex: 0x2A2F42)))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            weeklyRow
        }
    }

    /// The weekly Quick Clean: day, time and a switch.
    private var weeklyRow: some View {
        @Bindable var state = state
        let next = state.nextAutoClean
        let sub: String = !state.autoClean ? "Off · runs only when you start it"
            : state.quickPresets.isEmpty ? "Pick at least one preset above"
            : "Next: " + (next.map(Fmt.slot) ?? "—") + (state.deleteMode == .trash ? " · to the Trash" : " · deleted")
        return HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Run every week").font(Theme.ui(13, .medium))
                Text(sub).font(Theme.ui(11))
                    .foregroundStyle(!state.autoClean ? Theme.muted : state.quickPresets.isEmpty ? Theme.amber : Theme.riskColor(.safe))
            }
            Spacer(minLength: 6)
            if state.autoClean {
                PickerPill(label: WeeklySchedule.dayName(state.schedule.weekday), help: "Day") {
                    ForEach(WeeklySchedule.weekdays, id: \.self) { d in
                        Button(WeeklySchedule.dayName(d)) { state.schedule.weekday = d }
                    }
                }
                Text("at").font(Theme.ui(12)).foregroundStyle(Color(hex: 0xA3A8BC))
                PickerPill(label: WeeklySchedule.timeLabel(state.schedule.minutes), help: "Time") {
                    ForEach(WeeklySchedule.times, id: \.self) { m in
                        Button(WeeklySchedule.timeLabel(m)) { state.schedule.minutes = m }
                    }
                }
            }
            GradientSwitch(on: $state.autoClean).padding(.leading, 6)
                .help("Run Quick Clean every week")
        }
        .padding(.top, 12)
        .overlay(alignment: .top) { Rectangle().fill(Color(hex: 0x1F2334)).frame(height: 1) }
        .padding(.top, 2)
    }

    private var fullDiskAccess: some View {
        let on = state.fullDiskAccess
        return HStack(spacing: 12) {
            IconBox(symbol: on ? "checkmark.shield" : "exclamationmark.shield", color: on ? Theme.mint : Theme.amber)
            VStack(alignment: .leading, spacing: 2) {
                Text("Full Disk Access").font(Theme.ui(13, .semibold))
                Text(on ? "On. Sweep can see Library, Containers and Xcode data."
                        : "Off. Mail, Safari, app containers and protected folders are skipped.")
                    .font(Theme.ui(11)).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 0)
            if on {
                Text("Active").font(Theme.ui(11, .semibold)).foregroundStyle(Theme.riskColor(.safe))
                    .padding(.horizontal, 9).padding(.vertical, 3)
                    .background(Capsule().fill(Theme.mint.opacity(0.13)))
            } else {
                if state.fullDiskAccessAsked {
                    GhostButton(title: "Restart Sweep", height: 28, padding: 10, radius: 7) { Disk.relaunch() }
                        .help("macOS applies Full Disk Access after Sweep restarts")
                }
                GhostButton(title: "Grant access", height: 28, padding: 10, radius: 7) { FullDiskAccessHelper.shared.start(state) }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border))
    }

    // MARK: Right column

    private var behaviour: some View {
        @Bindable var state = state
        return VStack(spacing: 0) {
            row("Default delete mode", "Trash can be restored") {
                Segmented(options: [(DeleteMode.trash, "Trash"), (DeleteMode.permanent, "Permanent")], selection: $state.deleteMode, fill: Theme.field)
                    .onChange(of: state.deleteMode) { _, v in Prefs.deleteMode = v }
            }
            row("Project is inactive after", "Build folders are only suggested for those") {
                NumberField(value: $inactiveDays, unit: "days", range: 1...365)
                    .onChange(of: inactiveDays) { _, v in Prefs.inactiveDays = v }
            }
            row("Warn when free space drops below", "Notification and a red menu bar icon") {
                NumberField(value: $lowDisk, unit: "GB", range: 1...2000)
                    .onChange(of: lowDisk) { _, v in Prefs.lowDiskGB = v }
            }
            row("Menu bar icon", "Free space always in sight") {
                GradientSwitch(on: $menuBar).onChange(of: menuBar) { _, v in Prefs.menuBarIcon = v; state.menuBarIcon = v }
            }
            row("Launch at login", "Menu bar only, no window") {
                GradientSwitch(on: $login).onChange(of: login) { _, v in Prefs.launchAtLogin = v; login = Prefs.launchAtLogin }
            }
            row("Quit apps without asking", "e.g. Spotify before clearing its cache", last: true) {
                GradientSwitch(on: $quitApps).onChange(of: quitApps) { _, v in Prefs.quitAppsWithoutAsking = v }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border))
    }

    private var customRules: some View {
        HStack(spacing: 12) {
            IconBox(symbol: "curlybraces", color: Theme.blue)
            VStack(alignment: .leading, spacing: 2) {
                Text("Custom rules").font(Theme.ui(13, .semibold))
                Text("Your own cache paths in rules.json, picked up on the next scan.").font(Theme.ui(11)).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 0)
            GhostButton(title: "Open", height: 28, padding: 10, radius: 7) { openRules() }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border))
    }

    // MARK: Pieces

    private func cardHeader<T: View>(_ title: String, _ subtitle: String, @ViewBuilder trailing: () -> T) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.ui(13, .semibold))
                Text(subtitle).font(Theme.ui(11)).foregroundStyle(Theme.muted)
            }
            Spacer()
            trailing()
        }
    }

    private func row<C: View>(_ title: String, _ subtitle: String, last: Bool = false, @ViewBuilder control: () -> C) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.ui(13, .medium))
                Text(subtitle).font(Theme.ui(11)).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 8)
            control()
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { if !last { Rectangle().fill(Color(hex: 0x1F2334)).frame(height: 1) } }
    }

    private func addFolders(to list: KeyPath<SettingsView, [String]>) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = list == \.excluded
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        guard panel.runModal() == .OK else { return }
        let picked = panel.urls.map { FS.pretty($0.path) }
        if list == \.roots {
            for p in picked where !roots.contains(p) { roots.append(p) }
            Prefs.projectRoots = roots
            loadFolderInfo()
        } else {
            for p in picked where !excluded.contains(p) { excluded.append(p) }
            Prefs.excluded = excluded
        }
    }

    /// "16 folders" next to each project folder, counted off the main thread.
    private func loadFolderInfo() {
        let list = roots
        Task.detached(priority: .utility) {
            var info: [String: String] = [:]
            for p in list {
                let full = FS.expand(p)
                if !FS.exists(full) { info[p] = "Not found"; continue }
                if full.hasSuffix("/_work") || full.contains("actions-runner") { info[p] = "CI runner"; continue }
                let n = FS.children(full).filter { FS.isDir($0) && !($0 as NSString).lastPathComponent.hasPrefix(".") }.count
                info[p] = "\(n) folder\(n == 1 ? "" : "s")"
            }
            let result = info
            await MainActor.run { folderInfo = result }
        }
    }

    private func openRules() {
        let path = FS.home + "/Library/Application Support/Sweep/rules.json"
        if !FS.exists(path) {
            let sample = """
            [
              {
                "id": "my-tool",
                "category": "devTools",
                "title": "My tool cache",
                "paths": ["~/.mytool/cache"],
                "note": "Example rule. Risk: safe, review or caution.",
                "risk": "safe",
                "preset": "toolCaches"
              }
            ]
            """
            try? FS.fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try? sample.write(toFile: path, atomically: true, encoding: .utf8)
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }
}

private struct SettingsCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border))
    }
}

/// A dark pill that opens a menu, for the weekly Quick Clean's day and time.
private struct PickerPill<Items: View>: View {
    var label: String
    var help: String
    @ViewBuilder var items: Items

    var body: some View {
        Menu { items } label: {
            HStack(spacing: 5) {
                Text(label).font(Theme.ui(12, .semibold)).monospacedDigit()
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.muted)
            }
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 9).frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 7).fill(Theme.field))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color(hex: 0x2A2F42)))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(help)
    }
}

private struct IconBox: View {
    var symbol: String
    var color: Color
    var body: some View {
        Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(color)
            .frame(width: 36, height: 36)
            .background(RoundedRectangle(cornerRadius: 10).fill(color.opacity(0.14)))
    }
}

private struct FolderRow: View {
    var path: String
    var info: String
    var remove: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 10) {
            Text(path).font(Theme.mono(12)).lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            if hover {
                Button(action: remove) {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.muted)
                        .frame(width: 18, height: 18).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("Remove")
            } else {
                Text(info).font(Theme.ui(11)).foregroundStyle(info == "Not found" ? Theme.coral : Theme.muted)
            }
        }
        .padding(.horizontal, 12).frame(height: 36)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color(hex: 0x10121B)))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color(hex: 0x20243A)))
        .onHover { hover = $0 }
        .transition(.opacity)
    }
}

private struct ExcludedChip: View {
    var path: String
    var remove: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 6) {
            Text(path).font(Theme.mono(11)).foregroundStyle(Color(hex: 0xFFC4CA)).lineLimit(1)
            if hover {
                Button(action: remove) {
                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(Color(hex: 0xFFC4CA))
                }
                .buttonStyle(.plain).help("Remove")
            }
        }
        .padding(.horizontal, 9).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 7).fill(Theme.coral.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.coral.opacity(0.25)))
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hover = h } }
    }
}

/// Small right-aligned number field with a unit, as in the design.
private struct NumberField: View {
    @Binding var value: Int
    var unit: String
    var range: ClosedRange<Int>
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            TextField("", text: $text)
                .textFieldStyle(.plain)
                .multilineTextAlignment(.trailing)
                .font(Theme.ui(12, .semibold))
                .focused($focused)
                .padding(.horizontal, 8)
                .frame(width: 52, height: 28)
                .background(RoundedRectangle(cornerRadius: 7).fill(Theme.field))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(focused ? Theme.mint.opacity(0.6) : Color(hex: 0x2A2F42)))
                .onSubmit(commit)
                .onChange(of: focused) { _, f in if !f { commit() } }
            Text(unit).font(Theme.ui(12)).foregroundStyle(Color(hex: 0xA3A8BC))
        }
        .onAppear { text = "\(value)" }
    }

    private func commit() {
        if let n = Int(text.filter(\.isNumber)) { value = min(max(n, range.lowerBound), range.upperBound) }
        text = "\(value)"
    }
}

/// Placeholder card for the planned "ask Claude" feature, with the design's moving shine.
private struct AskClaudeTeaser: View {
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "sparkles").font(.system(size: 16, weight: .medium)).foregroundStyle(Color(hex: 0xB4AAFF))
                .frame(width: 36, height: 36)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.violet.opacity(0.18)))
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text("Ask Claude about unknown folders").font(Theme.ui(13, .semibold))
                    Text("v2 · SOON").font(Theme.ui(10, .bold)).foregroundStyle(Color(hex: 0xC9C2FF))
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Capsule().fill(Theme.violet.opacity(0.2)))
                }
                (Text("For large folders Sweep doesn't recognize, it sends only the name and structure (no file contents) to your local ")
                    + Text("claude -p").font(Theme.mono(11)).foregroundColor(Color(hex: 0xC9C2FF))
                    + Text(", using your Max plan."))
                    .font(Theme.ui(11)).foregroundStyle(Color(hex: 0xA3A8BC)).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background {
            TimelineView(.animation) { tl in
                GeometryReader { g in
                    // background-position slides 600 px every 4 s.
                    let t = tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 4) / 4
                    let shift = -300 + 600 * t
                    let base = Color(hex: 0x17142A), hi = Color(hex: 0x1C1836)
                    LinearGradient(stops: [.init(color: base, location: 0), .init(color: hi, location: 0.4), .init(color: base, location: 0.6),
                                           .init(color: base, location: 1)],
                                   startPoint: UnitPoint(x: (shift) / g.size.width, y: 0.3),
                                   endPoint: UnitPoint(x: (shift + 600) / g.size.width, y: 0.7))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.violet.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
    }
}

/// Lays children out left to right and wraps them onto new lines.
struct WrapLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width { x = 0; y += rowH + spacing; rowH = 0 }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            rowH = max(rowH, size.height)
        }
        return CGSize(width: proposal.width ?? maxX, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowH = max(rowH, size.height)
        }
    }
}
