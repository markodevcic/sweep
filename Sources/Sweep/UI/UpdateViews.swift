import AppKit
import SwiftUI

// MARK: - Update window

/// The update dialog over the main window: release notes, then one-click install.
struct UpdateOverlay: View {
    @Environment(AppState.self) private var state
    @State private var shown = false

    var body: some View {
        let u = state.updater
        ZStack {
            Color(hex: 0x06070B, alpha: 0.62).ignoresSafeArea().onTapGesture { u.later() }
            if let release = u.release {
                UpdatePanel(updater: u, release: release)
                    .scaleEffect(shown ? 1 : 0.96).offset(y: shown ? 0 : 14).opacity(shown ? 1 : 0)
            }
        }
        .onAppear { withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { shown = true } }
        .onExitCommand { u.later() }
    }
}

private struct UpdatePanel: View {
    var updater: Updater
    var release: Release

    private var busyStep: Int? {
        switch updater.phase {
        case .downloading: 0
        case .verifying: 1
        case .installing: 2
        case .restarting: 3
        default: nil
        }
    }

    private var failure: String? {
        if case .failed(let message) = updater.phase { return message }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            VStack(alignment: .leading, spacing: 8) {
                Text("WHAT'S NEW").font(Theme.ui(11)).tracking(1).foregroundStyle(Theme.muted)
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ReleaseNotes(text: release.notes)
                        Link("Full release notes on GitHub ↗", destination: release.page)
                            .font(Theme.ui(12)).foregroundStyle(Theme.mint).padding(.top, 2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                }
                .scrollIndicators(.automatic)
                .frame(maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0x171B28)))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(hex: 0x252A3D)))
            }
            .frame(maxHeight: .infinity)
            if let step = busyStep {
                progress(step)
                HStack(spacing: 10) {
                    Text("Sweep restarts by itself when it's done.").font(Theme.ui(12)).foregroundStyle(Theme.muted)
                    Spacer()
                    if updater.phase == .downloading {
                        GhostButton(title: "Cancel", height: 40, fontSize: 13, padding: 16, radius: 10) { updater.cancel() }
                    }
                }
                .frame(height: 40)
            } else if let failure {
                Notice(symbol: "exclamationmark.triangle", color: Theme.coral, text: failure)
                HStack(spacing: 10) {
                    GhostButton(title: "Later", height: 40, fontSize: 13, padding: 16, radius: 10) { updater.later() }
                    Spacer()
                    GhostButton(title: "Open on GitHub", height: 40, fontSize: 13, padding: 16, radius: 10) { NSWorkspace.shared.open(release.page) }
                    GradientButton(title: "Try again", padding: 20) { updater.install() }
                }
            } else {
                Notice(symbol: "checkmark.shield", color: Theme.mint, text: "Signed with Sweep's release certificate · checked before Sweep replaces itself.")
                HStack(spacing: 10) {
                    Button { updater.skip() } label: {
                        Text("Skip this version").font(Theme.ui(13, .medium)).foregroundStyle(Theme.muted)
                            .padding(.horizontal, 4).frame(height: 40).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    GhostButton(title: "Later", height: 40, fontSize: 13, padding: 16, radius: 10) { updater.later() }
                    if release.download != nil {
                        GradientButton(title: "Install and restart", symbol: "arrow.down.to.line", padding: 20) { updater.install() }
                    } else {
                        GradientButton(title: "Open on GitHub", trailingSymbol: "arrow.up.right", padding: 20) { NSWorkspace.shared.open(release.page) }
                    }
                }
            }
        }
        .padding(24)
        .frame(width: 560, height: 460)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(hex: 0x131622)))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color(hex: 0x2A2F45)))
        .background(RoundedRectangle(cornerRadius: 16).stroke(Theme.violet.opacity(0.08), lineWidth: 2).padding(-1))
        .shadow(color: .black.opacity(0.55), radius: 40, y: 30)
        .animation(.easeOut(duration: 0.2), value: updater.phase)
    }

    private var header: some View {
        let failed = failure != nil
        let eyebrow = failed ? "UPDATE FAILED" : busyStep != nil ? "INSTALLING UPDATE" : "UPDATE AVAILABLE"
        var facts = ["You have \(AppVersion.current)"]
        if let d = release.published { facts.append("released \(Fmt.ago(d))") }
        if release.size > 0 { facts.append(Fmt.bytes(release.size)) }
        return HStack(spacing: 14) {
            AppBadge(size: 52, logo: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(eyebrow).font(Theme.ui(11, .semibold)).tracking(1)
                    .foregroundStyle(failed ? Color(hex: 0xFF8A96) : Theme.mint)
                Text("Sweep \(release.version)").font(Theme.display(22, .bold)).tracking(-0.2)
                Text(facts.joined(separator: " · ")).font(Theme.ui(12)).foregroundStyle(Color(hex: 0xA3A8BC))
            }
        }
    }

    private func progress(_ step: Int) -> some View {
        let (label, detail): (String, String) = switch updater.phase {
        case .downloading:
            ("Downloading Sweep \(release.version)",
             String(format: "%.1f of %.1f MB", Double(updater.received) / 1e6, Double(max(updater.expected, updater.received)) / 1e6))
        case .verifying: ("Checking the signature", "Release certificate " + (Updater.certificate?.prefix(8).uppercased() ?? ""))
        case .installing: ("Replacing Sweep in \(Bundle.main.bundleURL.deletingLastPathComponent().lastPathComponent)", "")
        default: ("Restarting Sweep", "")
        }
        let fraction = updater.phase == .downloading ? updater.progress : 1
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(label).font(Theme.ui(12, .semibold))
                Spacer()
                Text(detail).font(Theme.ui(12)).monospacedDigit().foregroundStyle(Color(hex: 0xA3A8BC))
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(hex: 0x232838))
                    Capsule().fill(Theme.accent).frame(width: max(6, g.size.width * fraction))
                        .animation(.easeOut(duration: 0.2), value: fraction)
                }
            }
            .frame(height: 6)
            HStack(spacing: 16) {
                ForEach(Array(["Download", "Check signature", "Install", "Restart"].enumerated()), id: \.offset) { i, title in
                    HStack(spacing: 6) {
                        StepDot(state: i < step ? .done : i == step ? .active : .pending)
                        Text(title).font(Theme.ui(11, i == step ? .semibold : .medium))
                            .foregroundStyle(i == step ? Theme.text : Color(hex: 0xA3A8BC))
                    }
                }
            }
            .padding(.top, 2)
        }
    }

    private struct Notice: View {
        var symbol: String
        var color: Color
        var text: String
        var body: some View {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(color).frame(width: 16)
                Text(text).font(Theme.ui(12)).foregroundStyle(Color(hex: 0xC9CDDB)).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 10).fill(color.opacity(0.07)))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(color.opacity(0.25)))
        }
    }
}

private struct StepDot: View {
    enum State { case done, active, pending }
    var state: State
    @SwiftUI.State private var pulse = false

    var body: some View {
        ZStack {
            switch state {
            case .done:
                Circle().fill(Theme.mint.opacity(0.18))
                Image(systemName: "checkmark").font(.system(size: 7, weight: .black)).foregroundStyle(Theme.mint)
            case .active:
                Circle().fill(Theme.violet.opacity(pulse ? 0 : 0.45)).frame(width: pulse ? 16 : 8, height: pulse ? 16 : 8)
                Circle().fill(Theme.violet).frame(width: 8, height: 8)
            case .pending:
                Circle().strokeBorder(Color(hex: 0x3A3F55), lineWidth: 1.5).frame(width: 12, height: 12)
            }
        }
        .frame(width: 14, height: 14)
        .onAppear {
            withAnimation(.easeOut(duration: 1.2).repeatForever(autoreverses: false)) { pulse = true }
        }
    }
}

/// The app icon's look in small: the radar logo on a mint-violet tile.
struct AppBadge: View {
    var size: CGFloat = 36
    var logo: CGFloat = 22
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.27)
                .fill(LinearGradient(colors: [Theme.mint.opacity(0.22), Theme.violet.opacity(0.22)], startPoint: .topLeading, endPoint: .bottomTrailing))
            RoundedRectangle(cornerRadius: size * 0.27).strokeBorder(Theme.violet.opacity(0.25))
            LogoMark(size: logo)
        }
        .frame(width: size, height: size)
    }
}

/// GitHub release notes: headings, bullets and paragraphs, with inline markdown.
struct ReleaseNotes: View {
    enum Block: Hashable { case heading(String), bullet(String), text(String) }
    var text: String

    var body: some View {
        let blocks = Self.blocks(text)
        VStack(alignment: .leading, spacing: 8) {
            if blocks.isEmpty {
                Text("No release notes.").font(Theme.ui(13)).foregroundStyle(Theme.muted)
            }
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .heading(let s):
                    Text(Self.inline(s)).font(Theme.ui(12, .semibold)).foregroundStyle(Color(hex: 0xA3A8BC)).padding(.top, 2)
                case .bullet(let s):
                    HStack(alignment: .top, spacing: 10) {
                        Circle().fill(Theme.mint).frame(width: 6, height: 6).padding(.top, 6)
                        Text(Self.inline(s)).font(Theme.ui(13)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    }
                case .text(let s):
                    Text(Self.inline(s)).font(Theme.ui(13)).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .tint(Theme.mint)
    }

    static func blocks(_ markdown: String) -> [Block] {
        markdown.components(separatedBy: .newlines).compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("<!--") || line.hasPrefix("**Full Changelog**") { return nil }
            if line.hasPrefix("#") {
                let title = line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
                // The panel already says "What's new".
                let plain = title.lowercased().replacingOccurrences(of: "’", with: "'")
                return plain == "what's new" || plain == "changes" ? nil : .heading(title)
            }
            for marker in ["- ", "* ", "+ "] where line.hasPrefix(marker) {
                return .bullet(String(line.dropFirst(2)))
            }
            return .text(line)
        }
    }

    static func inline(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}

// MARK: - Settings card

struct UpdatesCard: View {
    @Environment(AppState.self) private var state

    var body: some View {
        @Bindable var u = state.updater
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                AppBadge()
                VStack(alignment: .leading, spacing: 2) {
                    (Text("Sweep \(AppVersion.current) ") + Text("· build \(AppVersion.build)").font(Theme.ui(13)).foregroundColor(Theme.muted))
                        .font(Theme.ui(13, .semibold))
                    status
                }
                Spacer(minLength: 8)
                if u.release != nil {
                    GradientButton(title: "See what's new", height: 28, fontSize: 12, radius: 7, padding: 11) { u.showSheet = true }
                } else if u.phase == .checking {
                    GhostButton(title: "Checking…", height: 28, padding: 10, radius: 7) {}
                        .disabled(true).opacity(0.6)
                } else {
                    GhostButton(title: "Check now", height: 28, padding: 10, radius: 7) {
                        Task { await u.check(manual: true) }
                    }
                }
            }
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Check for updates automatically").font(Theme.ui(13, .medium))
                    Text("Once a day, from GitHub releases").font(Theme.ui(11)).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 8)
                GradientSwitch(on: $u.autoCheck)
            }
            .padding(.top, 12)
            .overlay(alignment: .top) { Rectangle().fill(Color(hex: 0x1F2334)).frame(height: 1) }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.border))
        .animation(.easeOut(duration: 0.2), value: u.phase)
    }

    @ViewBuilder private var status: some View {
        let u = state.updater
        if let r = u.release {
            Text("Sweep \(r.version) is available" + (u.skipped == r.version ? " · skipped" : ""))
                .font(Theme.ui(11, .semibold)).foregroundStyle(Theme.riskColor(.safe))
        } else {
            switch u.phase {
            case .checking:
                Text("Checking GitHub for updates…").font(Theme.ui(11)).foregroundStyle(Theme.muted)
            case .checkFailed(let message):
                Text("Couldn't check. \(message)").font(Theme.ui(11)).foregroundStyle(Color(hex: 0xFF8A96))
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            default:
                TimelineView(.periodic(from: .now, by: 30)) { _ in
                    Text(u.lastChecked.map { "Up to date · checked \(Fmt.relative($0))" } ?? "Not checked yet")
                        .font(Theme.ui(11)).foregroundStyle(Theme.muted)
                }
            }
        }
    }
}

// MARK: - Sidebar and menu bar notices

struct UpdateNotice: View {
    var version: String
    var compact = false
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "arrow.down.to.line").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.mint)
                    .frame(width: compact ? 28 : 30, height: compact ? 28 : 30)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.mint.opacity(0.16)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(compact ? "Update available" : "Sweep \(version) is available").font(Theme.ui(12, .semibold))
                    Text(compact ? "Sweep \(version)" : "Install and restart in one click").font(Theme.ui(11)).foregroundStyle(Color(hex: 0xA3A8BC))
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                if compact {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.muted)
                } else {
                    Text("Update").font(Theme.ui(12, .semibold)).foregroundStyle(Theme.bg)
                        .padding(.horizontal, 11).frame(height: 26)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Theme.accent))
                }
            }
            .foregroundStyle(Theme.text)
            .padding(compact ? 10 : 9)
            .background(RoundedRectangle(cornerRadius: compact ? 10 : 12)
                .fill(LinearGradient(colors: [Theme.mint.opacity(hover ? 0.17 : 0.12), Theme.violet.opacity(hover ? 0.14 : 0.10)],
                                     startPoint: .leading, endPoint: .trailing)))
            .overlay(RoundedRectangle(cornerRadius: compact ? 10 : 12).strokeBorder(Theme.mint.opacity(0.3)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help("Sweep \(version) is available")
    }
}

/// "Check for Updates…" in the app menu.
struct CheckForUpdatesCommand: View {
    var state: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Check for Updates…") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
            if state.updater.release != nil {
                state.updater.showSheet = true
            } else {
                state.screen = .settings
                Task { await state.updater.check(manual: true) }
            }
        }
        .disabled(state.updater.isInstalling)
    }
}
