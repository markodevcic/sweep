import AppKit
import Foundation

struct ShellResult {
    var status: Int32
    var out: String
    var err: String
    var ok: Bool { status == 0 }
}

enum Shell {
    /// GUI apps start with a minimal PATH, so tools are looked up in the usual places.
    static let searchPaths: [String] = {
        let h = FS.home
        return [
            "/opt/homebrew/bin", "/opt/homebrew/sbin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin",
            "\(h)/.cargo/bin", "\(h)/go/bin", "\(h)/.local/bin", "\(h)/.bun/bin", "\(h)/.deno/bin",
            "\(h)/.orbstack/bin", "/Applications/Docker.app/Contents/Resources/bin",
            "/Applications/OrbStack.app/Contents/MacOS/xbin", "\(h)/fvm/default/bin", "\(h)/.pub-cache/bin"
        ]
    }()

    static var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = searchPaths.joined(separator: ":")
        env["NO_COLOR"] = "1"
        return env
    }

    private static var whichCache: [String: String?] = [:]
    private static let lock = NSLock()

    /// Absolute path of a command-line tool, or nil when it is not installed.
    static func which(_ name: String) -> String? {
        if name.hasPrefix("/") { return FileManager.default.isExecutableFile(atPath: name) ? name : nil }
        lock.lock(); defer { lock.unlock() }
        if let cached = whichCache[name] { return cached }
        let found = searchPaths.map { "\($0)/\(name)" }.first { FileManager.default.isExecutableFile(atPath: $0) }
        whichCache[name] = found
        return found
    }

    /// Runs a tool and waits for it. Never throws: a missing tool or a timeout returns a failed result.
    static func run(_ tool: String, _ args: [String], cwd: String? = nil, timeout: TimeInterval = 120) async -> ShellResult {
        guard let path = which(tool) else { return ShellResult(status: 127, out: "", err: "\(tool) not found") }
        return await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .utility).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: path)
                p.arguments = args
                p.environment = environment
                if let cwd { p.currentDirectoryURL = URL(fileURLWithPath: cwd) }
                let out = Pipe(), err = Pipe()
                p.standardOutput = out
                p.standardError = err
                p.standardInput = FileHandle.nullDevice
                do { try p.run() } catch {
                    cont.resume(returning: ShellResult(status: 126, out: "", err: error.localizedDescription))
                    return
                }
                // Resume exactly once: on exit, or shortly after a timeout even if the process ignores signals.
                let lock = NSLock()
                var resumed = false
                func finish(_ r: ShellResult) {
                    lock.lock(); defer { lock.unlock() }
                    guard !resumed else { return }
                    resumed = true
                    cont.resume(returning: r)
                }
                let pid = p.processIdentifier
                let timer = DispatchWorkItem {
                    guard p.isRunning else { return }
                    p.terminate()
                    DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
                        if p.isRunning { kill(pid, SIGKILL) }
                        DispatchQueue.global().asyncAfter(deadline: .now() + 1) {
                            finish(ShellResult(status: -1, out: "", err: "Timed out after \(Int(timeout)) s"))
                        }
                    }
                }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)
                var outData = Data(), errData = Data()
                let group = DispatchGroup()
                group.enter()
                DispatchQueue.global().async { outData = out.fileHandleForReading.readDataToEndOfFile(); group.leave() }
                group.enter()
                DispatchQueue.global().async { errData = err.fileHandleForReading.readDataToEndOfFile(); group.leave() }
                p.waitUntilExit()
                group.wait()
                timer.cancel()
                finish(ShellResult(status: p.terminationStatus,
                                   out: String(decoding: outData, as: UTF8.self),
                                   err: String(decoding: errData, as: UTF8.self)))
            }
        }
    }
}

enum FS {
    static let home = FileManager.default.homeDirectoryForCurrentUser.path
    static let fm = FileManager.default

    static func expand(_ p: String) -> String {
        p.hasPrefix("~") ? home + p.dropFirst() : p
    }

    static func pretty(_ p: String) -> String {
        p.hasPrefix(home) ? "~" + p.dropFirst(home.count) : p
    }

    static func exists(_ p: String) -> Bool { fm.fileExists(atPath: p) }

    static func isDir(_ p: String) -> Bool {
        var d: ObjCBool = false
        return fm.fileExists(atPath: p, isDirectory: &d) && d.boolValue
    }

    /// lstat only: unlike attributesOfItem it reads no extended attributes, which on
    /// Desktop/Documents/Downloads would make macOS show a privacy prompt.
    static func isSymlink(_ p: String) -> Bool {
        var st = stat()
        return lstat(p, &st) == 0 && (st.st_mode & S_IFMT) == S_IFLNK
    }

    /// Folders macOS guards with a consent prompt. Without Full Disk Access, touching them
    /// blocks until the user answers, so Sweep leaves them alone.
    static let protectedRoots: [String] = ["Desktop", "Documents", "Downloads", "Pictures", "Movies", "Music",
                                           "Library/Mobile Documents", "Library/Containers", "Library/Group Containers",
                                           "Library/Photos"]
        .map { home + "/" + $0 }

    static func isProtected(_ p: String) -> Bool {
        guard protectedRoots.contains(where: { p == $0 || p.hasPrefix($0 + "/") }) else { return false }
        return !Disk.hasFullDiskAccess
    }

    static func children(_ p: String) -> [String] {
        guard !isProtected(p) else { return [] }
        return ((try? fm.contentsOfDirectory(atPath: p)) ?? []).map { (p as NSString).appendingPathComponent($0) }
    }

    /// The file number (inode), which stays the same when an item moves within its volume.
    static func fileNumber(_ p: String) -> UInt64? {
        var st = stat()
        return lstat(p, &st) == 0 ? st.st_ino : nil
    }

    static let trash = home + "/.Trash"

    /// How many items the Trash holds. Listing it needs Full Disk Access; without it, the
    /// folder's link count tells: on APFS that is its entries plus two.
    static func trashCount() -> Int {
        let hidden = [".DS_Store", ".localized"]
        if Disk.hasFullDiskAccess {
            return children(trash).filter { !hidden.contains(($0 as NSString).lastPathComponent) }.count
        }
        var st = stat()
        guard lstat(trash, &st) == 0 else { return 0 }
        return max(0, Int(st.st_nlink) - 2 - hidden.filter { exists(trash + "/" + $0) }.count)
    }

    static func modified(_ p: String) -> Date? {
        (try? fm.attributesOfItem(atPath: p))?[.modificationDate] as? Date
    }

    static func read(_ p: String) -> String? { try? String(contentsOfFile: p, encoding: .utf8) }

    /// Allocated size on disk, measured with du (fast, handles permissions and hard links).
    static func size(_ p: String, timeout: TimeInterval = 300) async -> Int64 {
        guard exists(p), !isProtected(p) else { return 0 }
        var args = ["-skx"]
        // Measuring a parent of protected folders (home, ~/Library) without Full Disk Access:
        // skip those folders by name so du never triggers a prompt.
        if !Disk.hasFullDiskAccess && protectedRoots.contains(where: { $0.hasPrefix(p + "/") }) {
            for r in protectedRoots where r.hasPrefix(p + "/") { args += ["-I", (r as NSString).lastPathComponent] }
        }
        let r = await Shell.run("/usr/bin/du", args + [p], timeout: timeout)
        guard let kb = r.out.split(whereSeparator: { $0 == "\t" || $0 == " " }).first.flatMap({ Int64($0) }) else { return 0 }
        return kb * 1024
    }

    /// Sizes of many paths, a few at a time.
    static func sizes(_ paths: [String], concurrency: Int = 6) async -> [String: Int64] {
        var result: [String: Int64] = [:]
        await withTaskGroup(of: (String, Int64).self) { group in
            var it = paths.makeIterator()
            for _ in 0..<concurrency { if let p = it.next() { group.addTask { (p, await size(p)) } } }
            while let (p, s) = await group.next() {
                result[p] = s
                if let n = it.next() { group.addTask { (n, await size(n)) } }
            }
        }
        return result
    }
}

enum Apps {
    static func isRunning(bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    static func name(bundleID: String) -> String? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.localizedName
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
                .map { $0.deletingPathExtension().lastPathComponent }
    }

    static func processRunning(_ pattern: String) async -> Bool {
        await Shell.run("/usr/bin/pgrep", ["-f", pattern], timeout: 5).ok
    }

    /// Asks the app to quit and waits up to `timeout` seconds.
    static func quit(bundleID: String, timeout: TimeInterval = 8) async -> Bool {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        apps.forEach { $0.terminate() }
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if !isRunning(bundleID: bundleID) { return true }
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
        return !isRunning(bundleID: bundleID)
    }
}

enum Disk {
    struct Info: Equatable {
        var total: Int64
        var free: Int64
        var used: Int64 { total - free }
        var usedFraction: Double { total > 0 ? Double(used) / Double(total) : 0 }
        var name: String
        var format: String
    }

    static func info() -> Info {
        let url = URL(fileURLWithPath: "/")
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
                                         .volumeNameKey, .volumeLocalizedFormatDescriptionKey]
        let v = try? url.resourceValues(forKeys: keys)
        return Info(total: Int64(v?.volumeTotalCapacity ?? 0),
                    free: v?.volumeAvailableCapacityForImportantUsage ?? 0,
                    name: v?.volumeName ?? "Macintosh HD",
                    format: v?.volumeLocalizedFormatDescription ?? "APFS")
    }

    /// Full Disk Access cannot be queried directly. These files and folders are readable only
    /// with it, and touching them never shows a prompt. Any one of them is enough, since a
    /// user may not have Safari or Mail data. Cached for a second because scans ask often.
    static var hasFullDiskAccess: Bool {
        fdaLock.lock()
        defer { fdaLock.unlock() }
        if let c = fdaCache, Date().timeIntervalSince(c.at) < 1 { return c.value }
        let value = probeFullDiskAccess()
        fdaCache = (Date(), value)
        return value
    }

    private static let fdaLock = NSLock()
    private static var fdaCache: (at: Date, value: Bool)?

    private static func probeFullDiskAccess() -> Bool {
        let home = FS.home
        let files = [home + "/Library/Application Support/com.apple.TCC/TCC.db",
                     "/Library/Application Support/com.apple.TCC/TCC.db",
                     home + "/Library/Safari/Bookmarks.plist",
                     home + "/Library/Safari/CloudTabs.db"]
        for f in files {
            let fd = open(f, O_RDONLY)
            if fd >= 0 { close(fd); return true }
        }
        for d in [home + "/Library/Safari", home + "/Library/Mail"]
        where (try? FileManager.default.contentsOfDirectory(atPath: d)) != nil {
            return true
        }
        return false
    }

    /// Whether Sweep would have Full Disk Access after a restart. macOS applies a new grant only
    /// to a fresh process, so this asks one: a short-lived copy of Sweep (`--fda-check`) that
    /// macOS judges on its own instead of as part of this process.
    static func freshProcessHasFullDiskAccess() async -> Bool {
        await Task.detached(priority: .utility) {
            typealias SetDisclaim = @convention(c) (UnsafeMutablePointer<posix_spawnattr_t?>, Int32) -> Int32
            let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
            guard let exe = Bundle.main.executablePath,
                  let symbol = dlsym(rtldDefault, "responsibility_spawnattrs_setdisclaim") else { return false }
            var attr: posix_spawnattr_t?
            posix_spawnattr_init(&attr)
            defer { posix_spawnattr_destroy(&attr) }
            guard unsafeBitCast(symbol, to: SetDisclaim.self)(&attr, 1) == 0 else { return false }
            let args: [UnsafeMutablePointer<CChar>?] = [strdup(exe), strdup("--fda-check"), nil]
            defer { args.forEach { free($0) } }
            var pid: pid_t = 0
            guard posix_spawn(&pid, exe, nil, &attr, args, environ) == 0 else { return false }
            var status: Int32 = 0
            while waitpid(pid, &status, 0) == -1 { if errno != EINTR { return false } }
            return status == 0
        }.value
    }

    /// Quits and opens the app again once this process has exited.
    @MainActor
    static func relaunch() {
        reopenAfterExit()
        QuitGate.allowed = true
        NSApp.terminate(nil)
    }

    /// Opens the app again once this process has exited (at most 30 s later).
    static func reopenAfterExit() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "i=0; while /bin/kill -0 \"$1\" 2>/dev/null && [ $i -lt 150 ]; do /bin/sleep 0.2; i=$((i+1)); done; /usr/bin/open \"$0\"",
                       Bundle.main.bundlePath, String(getpid())]
        try? p.run()
    }

    /// From macOS 27.3 no link opens the Full Disk Access page itself, and its list takes no
    /// dragged apps: people open the page and add the app with +.
    static var fullDiskAccessByHand: Bool {
        if #available(macOS 27.3, *) { return true }
        return false
    }

    /// Opens the Full Disk Access page, or from macOS 27.3 Privacy & Security, scrolled to its row.
    static func openFullDiskAccessSettings() {
        let pane = fullDiskAccessByHand ? "com.apple.settings.PrivacySecurity.extension" : "com.apple.preference.security"
        if let url = URL(string: "x-apple.systempreferences:\(pane)?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }
}
