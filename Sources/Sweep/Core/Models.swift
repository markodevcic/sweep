import Foundation
import SwiftUI

/// How risky it is to delete an item.
enum Risk: String, Codable, CaseIterable, Comparable {
    case safe, review, caution

    var label: String {
        switch self {
        case .safe: "Safe"
        case .review: "Review"
        case .caution: "Caution"
        }
    }

    /// Shown when hovering a risk label.
    var explanation: String {
        switch self {
        case .safe: "Safe: rebuilt automatically when it is needed again. You only lose time on the next build or download. Selected by default."
        case .review: "Review: safe for your Mac, but you lose something you set up or may still use, like an emulator with its apps. Not selected by default, your call."
        case .caution: "Caution: cannot be restored once deleted. Check what is inside before cleaning. Never selected by default."
        }
    }

    static func < (a: Risk, b: Risk) -> Bool {
        let order: [Risk] = [.safe, .review, .caution]
        return order.firstIndex(of: a)! < order.firstIndex(of: b)!
    }
}

/// Top-level groups shown in the Results sidebar.
enum CategoryID: String, Codable, CaseIterable, Identifiable {
    case xcode, simulators, projects, worktrees, appCaches, devTools, sdks, containers, ides, aiTools, ci, installers, trashLogs, unknown

    var id: String { rawValue }

    var title: String {
        switch self {
        case .xcode: "Xcode"
        case .simulators: "Simulators & devices"
        case .projects: "Project build folders"
        case .worktrees: "Git worktrees"
        case .appCaches: "App caches"
        case .devTools: "Dev tool caches"
        case .sdks: "SDKs & toolchains"
        case .containers: "Containers"
        case .ides: "IDEs & editors"
        case .aiTools: "AI tools & models"
        case .ci: "CI runners"
        case .installers: "Installers"
        case .trashLogs: "Trash & logs"
        case .unknown: "Large & unknown"
        }
    }

    var hint: String {
        switch self {
        case .xcode: "Build cache, device symbols and archives."
        case .simulators: "Simulators without a runtime cannot start. Others can be erased."
        case .projects: "Build output next to a recognised project manifest. Rebuilt on the next build."
        case .worktrees: "Checked for merged branches and uncommitted changes."
        case .appCaches: "Temporary data apps recreate on their own."
        case .devTools: "Package manager caches. Packages are downloaded again when needed."
        case .sdks: "Toolchain versions no project references."
        case .containers: "Unused images, containers and build cache. Volumes are kept."
        case .ides: "Editor caches, logs and outdated extension versions."
        case .aiTools: "Chat history and downloaded models. Usually cannot be restored."
        case .ci: "Self-hosted runner leftovers."
        case .installers: "Disk images and installers you may no longer need."
        case .trashLogs: "Trash contents and app logs."
        case .unknown: "Big folders no rule recognises. Look before you delete."
        }
    }

    /// Short list of what the scan looks at, shown before the first scan.
    var scope: String {
        switch self {
        case .xcode: "DerivedData, archives, device support"
        case .simulators: "Unavailable and unused simulators"
        case .projects: "build, node_modules, .dart_tool, target"
        case .worktrees: "Merged or abandoned worktrees"
        case .appCaches: "Data apps recreate on their own"
        case .devTools: "npm, pip, Gradle, CocoaPods, Cargo"
        case .sdks: "Old Flutter, Node, Python, NDK versions"
        case .containers: "Docker images, build cache, disk image"
        case .ides: "Caches, logs, old extensions"
        case .aiTools: "Local models and chat history"
        case .ci: "Self-hosted runner leftovers"
        case .installers: ".dmg, .iso and .pkg files"
        case .trashLogs: "Trash contents and app logs"
        case .unknown: "Big folders no rule recognises"
        }
    }

    var color: Color {
        switch self {
        case .xcode, .devTools, .containers: Theme.blue
        case .simulators, .ides: Theme.violet
        case .projects, .worktrees: Theme.mint
        case .appCaches: Theme.amber
        case .sdks: Color(hex: 0x7DCBFF)
        case .aiTools: Theme.coral
        case .ci, .installers, .trashLogs, .unknown: Color(hex: 0xA3A8BC)
        }
    }

    var symbol: String {
        switch self {
        case .xcode: "hammer"
        case .simulators: "iphone"
        case .projects: "folder"
        case .worktrees: "arrow.triangle.branch"
        case .appCaches: "square.stack.3d.up"
        case .devTools: "shippingbox"
        case .sdks: "wrench.and.screwdriver"
        case .containers: "cube.transparent"
        case .ides: "chevron.left.forwardslash.chevron.right"
        case .aiTools: "sparkles"
        case .ci: "gearshape.2"
        case .installers: "opticaldiscdrive"
        case .trashLogs: "trash"
        case .unknown: "questionmark.folder"
        }
    }
}

/// Quick Clean presets. An item belongs to at most one.
enum Preset: String, Codable, CaseIterable, Identifiable {
    case toolCaches, buildFolders, derivedData, appCaches, containerCache, deadSimulators, runnerLeftovers, logsTrash

    var id: String { rawValue }

    var title: String {
        switch self {
        case .toolCaches: "Dev tool caches"
        case .buildFolders: "Project build folders"
        case .derivedData: "Xcode DerivedData"
        case .appCaches: "App caches"
        case .containerCache: "Container build cache"
        case .deadSimulators: "Dead simulators"
        case .runnerLeftovers: "Old runner versions"
        case .logsTrash: "Logs & Trash"
        }
    }

    var subtitle: String {
        switch self {
        case .toolCaches: "npm · pip · Gradle · Cargo · Go · CocoaPods…"
        case .buildFolders: "build · target · node_modules · .dart_tool…"
        case .derivedData: "Build cache for every Xcode project"
        case .appCaches: "~/Library/Caches and browser caches"
        case .containerCache: "Docker / Podman build cache"
        case .deadSimulators: "Simulators with a missing runtime"
        case .runnerLeftovers: "Self-hosted runner updates"
        case .logsTrash: "~/Library/Logs · Trash"
        }
    }

    static let defaultQuick: Set<Preset> = [.toolCaches, .buildFolders, .derivedData]
}

/// One shell command used by an item that is not a plain path removal.
struct ShellCommand: Codable, Hashable {
    var tool: String
    var args: [String]
    var cwd: String? = nil

    var display: String { ([tool.split(separator: "/").last.map(String.init) ?? tool] + args).joined(separator: " ") }
}

enum CleanupAction: Codable, Hashable {
    /// Remove these paths (Trash or permanent, depending on the chosen mode).
    case paths([String])
    /// Remove everything inside these folders but keep the folders.
    case contents([String])
    /// Run commands in order; all must succeed.
    case commands([ShellCommand])

    var isTrashable: Bool {
        if case .commands = self { return false }
        return true
    }
}

struct CleanupItem: Identifiable, Hashable {
    var id: String
    var category: CategoryID
    var title: String
    /// What happens after deleting it, in one line.
    var note: String
    /// Path or command shown under the title.
    var location: String
    var size: Int64
    var risk: Risk
    var lastUsed: Date? = nil
    var preset: Preset? = nil
    var action: CleanupAction
    /// A short warning chip, e.g. "Spotify is running".
    var warning: String? = nil
    /// Apps that must be quit first (bundle identifiers).
    var quitBundleIDs: [String] = []
    /// Shown but cannot be selected (e.g. a booted simulator).
    var blockedReason: String? = nil
    /// Not pre-selected even when safe (e.g. a project you are working on).
    var autoSelect: Bool = true
    /// The catalog entry that found it, e.g. "pub", when one entry gives one item.
    var source: String? = nil

    var isBlocked: Bool { blockedReason != nil }
    /// What "leave it alone" in Quick Clean remembers: the catalog entry, so it holds whatever
    /// paths the entry finds, or else the item itself.
    var skipKey: String { source ?? id }
    /// Unticked on Quick Clean's page: no Quick Clean takes it and Smart Scan doesn't preselect it.
    nonisolated var isSkipped: Bool { Prefs.skipped.contains(skipKey) }
}

enum DeleteMode: String, Codable, CaseIterable {
    case trash, permanent
    var label: String { self == .trash ? "Move to Trash" : "Delete permanently" }
}

/// Something a cleanup moved to the Trash. Its file number tells it from another item that
/// takes the same name there later.
struct TrashedItem: Codable, Hashable, Sendable {
    var path: String
    var file: UInt64

    init?(_ path: String) {
        guard let file = FS.fileNumber(path) else { return nil }
        self.path = path
        self.file = file
    }

    /// Still in the Trash, and still the same item.
    var isThere: Bool {
        (path.contains("/.Trash/") || path.contains("/.Trashes/")) && FS.fileNumber(path) == file
    }
}

struct HistoryEntry: Codable, Identifiable {
    struct Line: Codable, Hashable {
        var title: String
        var category: CategoryID
        var size: Int64
        var ok: Bool
        var error: String?
        /// Where it went in the Trash. Nil when it was deleted for good, and in entries from
        /// before Sweep 1.2.1, which didn't keep it.
        var trashed: [TrashedItem]? = nil
    }

    var id = UUID()
    var date: Date
    var scope: String
    var mode: DeleteMode
    var freeBefore: Int64
    var freeAfter: Int64
    var lines: [Line]

    var cleaned: Int64 { lines.filter(\.ok).reduce(0) { $0 + $1.size } }
    var okCount: Int { lines.filter(\.ok).count }
}

enum Fmt {
    /// Decimal units like Finder, always with an English decimal point.
    static func bytes(_ b: Int64) -> String {
        if b <= 0 { return "0 B" }
        let v = Double(b)
        let (n, u): (Double, String) = v >= 1e12 ? (v / 1e12, "TB") : v >= 1e9 ? (v / 1e9, "GB") : v >= 1e6 ? (v / 1e6, "MB") : (v / 1e3, "KB")
        let s = n >= 100 ? String(format: "%.0f", n) : String(format: "%.1f", n)
        return (s.hasSuffix(".0") ? String(s.dropLast(2)) : s) + " " + u
    }

    static func gb(_ b: Int64) -> String { bytes(b) }

    /// "1 item", "3 items".
    static func items(_ n: Int) -> String { "\(n) item\(n == 1 ? "" : "s")" }

    /// "Dec 10, 2026", always in English like the rest of the UI.
    static func day(_ d: Date) -> String { dayFormatter.string(from: d) }
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "MMM d, yyyy"
        return f
    }()

    /// "42 s" or "1 min 04 s".
    static func duration(_ t: TimeInterval) -> String {
        let s = Int(t.rounded())
        return s < 60 ? "\(s) s" : String(format: "%d min %02d s", s / 60, s % 60)
    }

    /// "just now", "5 minutes ago", "3 hours ago", then like `ago`.
    static func relative(_ date: Date) -> String {
        let s = Date().timeIntervalSince(date)
        if s < 60 { return "just now" }
        if s < 3600 { let m = Int(s / 60); return m == 1 ? "a minute ago" : "\(m) minutes ago" }
        if s < 3600 * 20 { let h = Int(s / 3600); return h == 1 ? "an hour ago" : "\(h) hours ago" }
        return ago(date)
    }

    static func ago(_ date: Date?) -> String {
        guard let date else { return "—" }
        let s = Date().timeIntervalSince(date)
        if s < 3600 * 20 { return "today" }
        let d = Int(s / 86400)
        if d < 2 { return "yesterday" }
        if d < 14 { return "\(d) days ago" }
        if d < 60 { return "\(d / 7) wk ago" }
        if d < 365 { return "\(d / 30) mo ago" }
        return "\(d / 365) yr ago"
    }
}
