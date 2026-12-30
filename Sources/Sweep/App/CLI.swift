import Foundation

/// `Sweep --scan-report` prints what a scan finds and exits. Read-only; useful for checking rules.
enum CLI {
    static func runIfRequested() {
        if let i = CommandLine.arguments.firstIndex(of: "--fda-probe"), i + 1 < CommandLine.arguments.count {
            fdaProbe(to: CommandLine.arguments[i + 1])
        }
        // Says through the exit code whether a fresh Sweep has Full Disk Access.
        if CommandLine.arguments.contains("--fda-check") { exit(Disk.hasFullDiskAccess ? 0 : 1) }
        guard CommandLine.arguments.contains("--scan-report") else { return }
        Task { @MainActor in
            let start = Date()
            let items = await ScanEngine.run(settings: Prefs.scanSettings(), onPath: { _ in }, onCategoryStart: { _ in }, onItems: { _, _, _ in })
            for c in ScanEngine.displayOrder {
                let list = items.filter { $0.category == c }.sorted { $0.size > $1.size }
                guard !list.isEmpty else { continue }
                print("\n== \(c.title) · \(Fmt.gb(list.reduce(0) { $0 + $1.size }))")
                for i in list {
                    let flags = [i.preset.map { "[\($0.rawValue)]" }, i.warning.map { "⚠ \($0)" }, i.blockedReason.map { "⛔ \($0)" }].compactMap { $0 }.joined(separator: " ")
                    print(String(format: "  %10@  %-8@ %@  — %@ %@", Fmt.bytes(i.size), i.risk.label, i.title, i.location, flags))
                }
            }
            print("\nTotal \(Fmt.gb(items.reduce(0) { $0 + $1.size })) in \(items.count) items, \(Int(Date().timeIntervalSince(start)))s")
            exit(0)
        }
        // Keep the main queue free for the scan's main-actor callbacks.
        dispatchMain()
    }

    /// `open -n Sweep.app --args --fda-probe <file>`: which Full Disk Access locations this
    /// app can read, written to <file>. Launch it with `open` so macOS checks Sweep itself.
    private static func fdaProbe(to out: String) -> Never {
        let home = FS.home
        let files = [home + "/Library/Application Support/com.apple.TCC/TCC.db",
                     "/Library/Application Support/com.apple.TCC/TCC.db",
                     home + "/Library/Safari/Bookmarks.plist",
                     home + "/Library/Safari/History.db"]
        let dirs = [home + "/Library/Safari", home + "/Library/Mail", home + "/Library/Messages",
                    home + "/Library/Group Containers/group.com.apple.usernoted", home + "/Library/Cookies"]
        var lines = ["pid \(getpid())  bundle \(Bundle.main.bundlePath)", "hasFullDiskAccess \(Disk.hasFullDiskAccess)"]
        for f in files {
            let fd = open(f, O_RDONLY)
            let e = errno
            if fd >= 0 { close(fd) }
            lines.append("file \(fd >= 0 ? "OK " : "ERR") \(fd >= 0 ? "" : String(cString: strerror(e)))  \(f)")
        }
        for d in dirs {
            do {
                let n = try FileManager.default.contentsOfDirectory(atPath: d).count
                lines.append("dir  OK  \(n) entries  \(d)")
            } catch {
                lines.append("dir  ERR \(((error as NSError).userInfo[NSUnderlyingErrorKey] as? NSError)?.localizedDescription ?? error.localizedDescription)  \(d)")
            }
        }
        try? (lines.joined(separator: "\n") + "\n").write(toFile: out, atomically: true, encoding: .utf8)
        exit(0)
    }
}
