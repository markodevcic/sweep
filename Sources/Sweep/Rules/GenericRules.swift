import Foundation

/// Catches caches no catalog entry knows about, using macOS and Chromium conventions.
struct AppCachesRule: ScanRule {
    let category = CategoryID.appCaches

    /// Apple caches are recreated too, but some are protected or in active use by the system.
    static let skipPrefixes = ["com.apple.", "CloudKit", "FamilyCircle", "Metadata", "GeoServices", "PassKit", "familycircled"]
    static let chromiumCacheDirs = ["Cache", "Code Cache", "GPUCache", "DawnCache", "DawnGraphiteCache", "GrShaderCache",
                                    "ShaderCache", "Service Worker/CacheStorage", "Service Worker/ScriptCache", "Cache.noindex"]

    func scan(_ ctx: ScanContext) async -> [CleanupItem] {
        let claimed = Catalog.claimedPaths()
        var candidates: [(path: String, title: String, bundleID: String?)] = []

        // ~/Library/Caches/<bundle id or vendor>
        for p in FS.children(FS.home + "/Library/Caches") where FS.isDir(p) {
            let name = (p as NSString).lastPathComponent
            guard !claimed.contains(p), !Self.skipPrefixes.contains(where: name.hasPrefix) else { continue }
            candidates.append((p, displayName(name), looksLikeBundleID(name) ? name : nil))
        }
        // ~/.cache (XDG tools)
        for p in FS.children(FS.home + "/.cache") where FS.isDir(p) && !claimed.contains(p) {
            let name = (p as NSString).lastPathComponent
            if ["huggingface", "lm-studio", "puppeteer", "uv", "codex-runtimes"].contains(name) { continue }
            candidates.append((p, "\(name) (~/.cache)", nil))
        }
        // Sandboxed apps keep caches in their container. Reading another app's container without
        // Full Disk Access makes macOS ask "access data from other apps" and blocks until answered.
        for c in Disk.hasFullDiskAccess ? FS.children(FS.home + "/Library/Containers") : [] {
            let bundleID = (c as NSString).lastPathComponent
            guard !bundleID.hasPrefix("com.apple.") else { continue }
            let p = c + "/Data/Library/Caches"
            if FS.isDir(p) { candidates.append((p, Apps.name(bundleID: bundleID) ?? bundleID, bundleID)) }
        }

        for c in candidates { ctx.report(c.path) }
        let sizes = await FS.sizes(candidates.map(\.path), concurrency: 8)
        var items: [CleanupItem] = candidates.compactMap { c in
            let size = sizes[c.path] ?? 0
            guard size >= 50_000_000 else { return nil }
            var item = CleanupItem(id: "cache:\(c.path)", category: .appCaches, title: c.title,
                                   note: "Recreated by the app as needed", location: FS.pretty(c.path), size: size,
                                   risk: .safe, lastUsed: FS.modified(c.path), preset: .appCaches, action: .contents([c.path]))
            if let id = c.bundleID, Apps.isRunning(bundleID: id) {
                item.quitBundleIDs = [id]
                item.warning = "\(Apps.name(bundleID: id) ?? c.title) is running"
            }
            return item
        }
        items += await chromiumCaches(ctx, claimed: claimed)
        return items
    }

    /// Browsers and Electron apps (Slack, Discord, Teams, Chrome…) keep caches in Application Support.
    private func chromiumCaches(_ ctx: ScanContext, claimed: Set<String>) async -> [CleanupItem] {
        let support = FS.home + "/Library/Application Support"
        var perApp: [String: [String]] = [:]
        for app in FS.children(support) where FS.isDir(app) {
            let appName = (app as NSString).lastPathComponent
            if ["Code", "Cursor", "Windsurf", "Claude"].contains(appName) { continue }   // own catalog entries
            var bases = [app]
            // Vendor folders and browser profiles: Google/Chrome/Default, BraveSoftware/Brave-Browser/Profile 1…
            for sub in FS.children(app) where FS.isDir(sub) {
                bases.append(sub)
                for profile in FS.children(sub) where FS.isDir(profile) { bases.append(profile) }
            }
            for base in bases {
                for dir in Self.chromiumCacheDirs {
                    let p = base + "/" + dir
                    if FS.isDir(p) && !claimed.contains(p) { perApp[app, default: []].append(p) }
                }
            }
        }
        var items: [CleanupItem] = []
        for (app, paths) in perApp {
            paths.forEach(ctx.report)
            let total = await FS.sizes(paths).values.reduce(0, +)
            guard total >= 50_000_000 else { continue }
            let name = (app as NSString).lastPathComponent
            var item = CleanupItem(id: "chromium:\(app)", category: .appCaches, title: "\(name) web caches",
                                   note: "Browser-engine caches, rebuilt while you use the app",
                                   location: FS.pretty(app) + " · \(paths.count) cache folder\(paths.count == 1 ? "" : "s")",
                                   size: total, risk: .safe, lastUsed: paths.compactMap(FS.modified).max(),
                                   preset: .appCaches, action: .contents(paths))
            if let running = runningApp(named: name) {
                item.quitBundleIDs = [running]
                item.warning = "\(name) is running"
            }
            items.append(item)
        }
        return items
    }

    private func looksLikeBundleID(_ s: String) -> Bool { s.split(separator: ".").count >= 3 }

    private func displayName(_ folder: String) -> String {
        if looksLikeBundleID(folder), let n = Apps.name(bundleID: folder) { return n }
        return folder
    }

    private func runningApp(named name: String) -> String? {
        NSWorkspaceRunning.apps.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.bundleID
    }
}

import AppKit

enum NSWorkspaceRunning {
    static var apps: [(name: String, bundleID: String)] {
        NSWorkspace.shared.runningApplications.compactMap { a in
            guard let n = a.localizedName, let id = a.bundleIdentifier else { return nil }
            return (n, id)
        }
    }
}

/// Big folders that nothing else claimed. Shown for review only.
struct UnknownLargeRule {
    static func scan(_ ctx: ScanContext, claimedBy items: [CleanupItem]) async -> [CleanupItem] {
        let claimed = items.flatMap { item -> [String] in
            switch item.action {
            case .paths(let p), .contents(let p): return p
            case .commands: return [FS.expand(item.location)]
            }
        }
        let skipNames: Set<String> = ["Library", "Applications", "Desktop", "Documents", "Downloads", "Movies", "Music",
                                      "Pictures", "Public", "Projects", ".Trash", ".ssh", ".gnupg", ".password-store",
                                      "MobileSync", "com.apple.TCC", "AddressBook", "CallHistoryDB", "Knowledge"]
        var candidates = FS.children(FS.home + "/Library/Application Support").filter(FS.isDir)
        candidates += FS.children(FS.home).filter { ($0 as NSString).lastPathComponent.hasPrefix(".") && FS.isDir($0) }
        candidates = candidates.filter { c in
            let name = (c as NSString).lastPathComponent
            if skipNames.contains(name) || name.hasPrefix("com.apple.") { return false }
            // Skip folders that already contain (or are inside) something we offer.
            return !claimed.contains { $0 == c || $0.hasPrefix(c + "/") || c.hasPrefix($0 + "/") }
        }
        candidates.forEach(ctx.report)
        let sizes = await FS.sizes(candidates, concurrency: 6)
        return candidates.compactMap { c in
            let size = sizes[c] ?? 0
            guard size >= 1_000_000_000 else { return nil }
            return CleanupItem(id: "unknown:\(c)", category: .unknown, title: (c as NSString).lastPathComponent,
                               note: "Sweep does not know what this is. Check before deleting.",
                               location: FS.pretty(c), size: size, risk: .caution, lastUsed: FS.modified(c),
                               action: .paths([c]), autoSelect: false)
        }
    }
}
