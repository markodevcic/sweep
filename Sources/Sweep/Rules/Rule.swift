import Foundation

/// Settings a scan needs. Captured once when the scan starts.
struct ScanSettings {
    var projectRoots: [String]
    var excluded: [String]
    var inactiveDays: Int
}

final class ScanContext: @unchecked Sendable {
    let settings: ScanSettings
    let projects: ProjectIndex
    private let onPath: (String) -> Void
    private var lastReport = Date.distantPast
    private let lock = NSLock()

    init(settings: ScanSettings, onPath: @escaping (String) -> Void) {
        self.settings = settings
        self.projects = ProjectIndex(roots: settings.projectRoots)
        self.onPath = onPath
    }

    /// Tells the UI which path is being looked at (throttled).
    func report(_ path: String) {
        lock.lock()
        let now = Date()
        let due = now.timeIntervalSince(lastReport) > 0.08
        if due { lastReport = now }
        lock.unlock()
        if due { onPath(FS.pretty(path)) }
    }
}

/// A rule finds items for one category. Rules are independent and run in parallel.
protocol ScanRule {
    var category: CategoryID { get }
    func scan(_ ctx: ScanContext) async -> [CleanupItem]
}

/// Builds an item for a single path, measuring it.
func pathItem(_ path: String, category: CategoryID, title: String, note: String, risk: Risk,
              preset: Preset? = nil, keepFolder: Bool = false, minSize: Int64 = 1_000_000,
              ctx: ScanContext) async -> CleanupItem? {
    guard FS.exists(path) else { return nil }
    ctx.report(path)
    let size = await FS.size(path)
    guard size >= minSize else { return nil }
    return CleanupItem(id: "\(category.rawValue):\(path)", category: category, title: title, note: note,
                       location: FS.pretty(path), size: size, risk: risk, lastUsed: FS.modified(path),
                       preset: preset, action: keepFolder ? .contents([path]) : .paths([path]))
}

enum Glob {
    /// Expands `*` and `?` in any path component, e.g. `~/Library/Caches/JetBrains/*/caches`.
    static func expand(_ pattern: String) -> [String] {
        let path = FS.expand(pattern)
        guard path.contains("*") || path.contains("?") else { return FS.exists(path) ? [path] : [] }
        var results = ["/"]
        for comp in path.split(separator: "/").map(String.init) {
            var next: [String] = []
            for base in results {
                if comp.contains("*") || comp.contains("?") {
                    for child in (try? FS.fm.contentsOfDirectory(atPath: base)) ?? [] where fnmatch(comp, child, 0) == 0 {
                        next.append((base as NSString).appendingPathComponent(child))
                    }
                } else {
                    let p = (base as NSString).appendingPathComponent(comp)
                    if FS.exists(p) { next.append(p) }
                }
            }
            results = next
            if results.isEmpty { break }
        }
        return results
    }

    static func matches(_ pattern: String, _ name: String) -> Bool { fnmatch(pattern, name, 0) == 0 }
}
