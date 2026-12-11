import Foundation

enum Cleaner {
    struct Outcome {
        var ok: Bool
        var error: String?
        /// Where moved items ended up in the Trash, so they can be deleted for good later.
        var trashed: [URL] = []
    }

    /// Cleans one item. Never throws; the outcome says what happened.
    static func clean(_ item: CleanupItem, mode: DeleteMode, quitApps: Bool) async -> Outcome {
        if let reason = item.blockedReason { return Outcome(ok: false, error: reason) }

        for id in item.quitBundleIDs where Apps.isRunning(bundleID: id) {
            guard quitApps else { return Outcome(ok: false, error: "\(Apps.name(bundleID: id) ?? id) is running") }
            guard await Apps.quit(bundleID: id) else { return Outcome(ok: false, error: "Could not quit \(Apps.name(bundleID: id) ?? id)") }
        }

        switch item.action {
        case .paths(let paths):
            return await remove(paths, mode: mode)
        case .contents(let dirs):
            return await remove(dirs.flatMap(FS.children), mode: mode)
        case .commands(let cmds):
            guard !cmds.isEmpty else { return Outcome(ok: false, error: "Nothing to run") }
            for c in cmds {
                let r = await Shell.run(c.tool, c.args, cwd: c.cwd, timeout: 900)
                if !r.ok {
                    let msg = (r.err.isEmpty ? r.out : r.err).trimmingCharacters(in: .whitespacesAndNewlines)
                    return Outcome(ok: false, error: msg.split(separator: "\n").last.map(String.init) ?? "exit \(r.status)")
                }
            }
            return Outcome(ok: true)
        }
    }

    private static func remove(_ paths: [String], mode: DeleteMode) async -> Outcome {
        await Task.detached(priority: .userInitiated) {
            var failures: [String] = []
            var trashed: [URL] = []
            let trash = FS.home + "/.Trash"
            for p in paths where FS.exists(p) || FS.isSymlink(p) {
                // Items already in the Trash can only be deleted for good.
                let permanent = mode == .permanent || p.hasPrefix(trash + "/")
                do {
                    if permanent {
                        try removeForce(p)
                    } else {
                        var moved: NSURL?
                        try FS.fm.trashItem(at: URL(fileURLWithPath: p), resultingItemURL: &moved)
                        if let moved { trashed.append(moved as URL) }
                    }
                } catch {
                    failures.append((p as NSString).lastPathComponent)
                }
            }
            if failures.isEmpty { return Outcome(ok: true, trashed: trashed) }
            if failures.count == paths.count { return Outcome(ok: false, error: "Permission denied or in use") }
            return Outcome(ok: true, error: "\(failures.count) of \(paths.count) could not be removed", trashed: trashed)
        }.value
    }

    /// Go's module cache and some package stores are read-only; make them writable and retry.
    private static func removeForce(_ p: String) throws {
        do {
            try FS.fm.removeItem(atPath: p)
        } catch {
            for (tool, args) in [("/bin/chmod", ["-R", "u+w", p]), ("/bin/rm", ["-rf", p])] {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: tool)
                proc.arguments = args
                proc.standardError = FileHandle.nullDevice
                try proc.run()
                proc.waitUntilExit()
            }
            if FS.exists(p) { throw error }
        }
    }

    /// Deletes for good what an earlier clean moved to the Trash. Only paths that are still in a
    /// Trash folder are touched, so anything the user put back stays where it is.
    static func deleteFromTrash(_ urls: [URL]) async {
        await Task.detached(priority: .userInitiated) {
            for url in urls {
                let p = url.path
                guard p.contains("/.Trash/") || p.contains("/.Trashes/"), FS.exists(p) || FS.isSymlink(p) else { continue }
                try? removeForce(p)
            }
        }.value
    }

    static func emptyTrash() async -> Outcome {
        await remove(FS.children(FS.home + "/.Trash"), mode: .permanent)
    }
}
