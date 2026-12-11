import AppKit
import CoreServices
import Foundation
import Observation
import Security

/// A release published on GitHub.
struct Release: Equatable, Sendable {
    var version: String
    var notes: String
    var published: Date?
    var page: URL
    var download: URL?
    var size: Int64
}

enum AppVersion {
    static var current: String { info("CFBundleShortVersionString") ?? "0" }
    static var build: String { info("CFBundleVersion") ?? "0" }

    private static func info(_ key: String) -> String? {
        Bundle.main.object(forInfoDictionaryKey: key) as? String
    }

    /// [1, 2, 0] for "v1.2.0". Anything after "-" or "+" is ignored.
    static func parts(_ version: String) -> [Int] {
        var s = version.trimmingCharacters(in: .whitespaces)
        if s.first == "v" || s.first == "V" { s.removeFirst() }
        let core = s.split(whereSeparator: { $0 == "-" || $0 == "+" }).first.map(String.init) ?? s
        return core.split(separator: ".").map { Int($0.filter(\.isNumber)) ?? 0 }
    }

    /// "1.2.0" for the tag "v1.2.0".
    static func clean(_ version: String) -> String {
        parts(version).map(String.init).joined(separator: ".")
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }
}

enum UpdateError: LocalizedError {
    case rateLimited, http(Int), noDownload, badDownload, mount, noApp, signature
    case notNewer(String), translocated, notWritable(String), blocked

    var errorDescription: String? {
        switch self {
        case .rateLimited: "GitHub is limiting requests right now. Try again in an hour."
        case .http(let code): "GitHub answered with error \(code)."
        case .noDownload: "This release has no disk image to install."
        case .badDownload: "The download was incomplete. Try again."
        case .mount: "Couldn't open the downloaded disk image."
        case .noApp: "The disk image doesn't contain Sweep."
        case .signature: "The download isn't signed with Sweep's release certificate, so Sweep didn't install it. Your current version is untouched."
        case .notNewer(let v): "The download is Sweep \(v), not a newer version, so Sweep didn't install it."
        case .translocated: "Sweep is running from a temporary location. Move it to Applications, open it from there and try again."
        case .notWritable(let dir): "Sweep can't write to \(dir). Download the update from GitHub instead."
        case .blocked: "macOS stopped Sweep from replacing itself. Turn on Sweep in System Settings › Privacy & Security › App Management, then try again."
        }
    }
}

/// Checks GitHub for a newer release and installs it: download the disk image, check that
/// it is signed with the release certificate, swap the app bundle and restart.
@MainActor
@Observable
final class Updater {
    enum Phase: Equatable {
        case idle, checking, upToDate, available
        case downloading, verifying, installing, restarting
        /// Installing failed. The current version is untouched.
        case failed(String)
        case checkFailed(String)
    }

    var phase: Phase = .idle
    var release: Release?
    var lastChecked: Date? = Prefs.updateLastChecked
    var showSheet = false
    var received: Int64 = 0
    var expected: Int64 = 0
    var autoCheck = Prefs.updateAutoCheck {
        didSet { Prefs.updateAutoCheck = autoCheck }
    }
    var skipped = Prefs.updateSkipped

    private var work: Task<Void, Never>?
    private var started = false

    // MARK: Configuration (Info.plist, so a fork can point at its own repository and certificate)

    nonisolated static var repository: String { plist("SweepUpdateRepository") ?? "markodevcic/sweep" }
    /// SHA-1 of the certificate releases are signed with (scripts/make-release-key.sh).
    nonisolated static var certificate: String? {
        plist("SweepUpdateCertificate").map { $0.lowercased() }.flatMap {
            $0.count == 40 && $0.allSatisfy(\.isHexDigit) ? $0 : nil
        }
    }
    static var releasesPage: URL { URL(string: "https://github.com/\(repository)/releases")! }

    /// `-updateFeedURL <url>` (or the same user default) points the check at another JSON
    /// in GitHub's release format, for testing.
    nonisolated static var feed: URL {
        if let s = UserDefaults.standard.string(forKey: "updateFeedURL"), let url = URL(string: s) { return url }
        return URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!
    }

    nonisolated private static func plist(_ key: String) -> String? {
        (Bundle.main.object(forInfoDictionaryKey: key) as? String).flatMap { $0.isEmpty ? nil : $0 }
    }

    // MARK: State for the UI

    var isInstalling: Bool {
        [.downloading, .verifying, .installing, .restarting].contains(phase)
    }

    /// The version the sidebar and the menu bar point at: a newer release that wasn't skipped.
    var notice: String? {
        guard let r = release, skipped != r.version else { return nil }
        return r.version
    }

    var progress: Double {
        expected > 0 ? min(1, Double(received) / Double(expected)) : 0
    }

    // MARK: Checking

    /// Checks shortly after launch, then about once a day while Sweep runs.
    func start() {
        // Demo mode stays offline unless a test feed is given.
        guard !started, !Demo.enabled || UserDefaults.standard.string(forKey: "updateFeedURL") != nil else { return }
        started = true
        Task {
            try? await Task.sleep(for: .seconds(4))
            await checkIfDue(force: true)
        }
    }

    func checkIfDue(force: Bool = false) async {
        guard autoCheck, !isInstalling, phase != .checking else { return }
        if !force, let last = lastChecked, Date().timeIntervalSince(last) < 22 * 3600 { return }
        await check(manual: false)
    }

    /// A manual check opens the update window when there is something new; an automatic one
    /// opens it once per version, and posts a notification if Sweep has no window open.
    func check(manual: Bool) async {
        guard !isInstalling, phase != .checking else { return }
        let before = phase
        phase = .checking
        do {
            let found = try await Self.fetchLatest()
            lastChecked = Date()
            Prefs.updateLastChecked = lastChecked
            guard let found, AppVersion.isNewer(found.version, than: AppVersion.current) else {
                release = nil
                phase = .upToDate
                return
            }
            release = found
            phase = .available
            if manual {
                showSheet = true
            } else if skipped != found.version && Prefs.updateAnnounced != found.version {
                Prefs.updateAnnounced = found.version
                showSheet = true
                if !Self.mainWindowVisible {
                    Notifier.post("Sweep \(found.version) is available", "Open Sweep to install it in one click.")
                }
            }
        } catch {
            if release != nil {
                phase = .available
            } else if manual {
                phase = .checkFailed(Self.message(error))
            } else {
                phase = before == .checking ? .idle : before
            }
        }
    }

    nonisolated static func fetchLatest() async throws -> Release? {
        var req = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        req.setValue("Sweep/\(AppVersion.current)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse {
            // 404: the repository has no published release yet.
            if http.statusCode == 404 { return nil }
            if http.statusCode == 403 || http.statusCode == 429 { throw UpdateError.rateLimited }
            guard (200..<300).contains(http.statusCode) else { throw UpdateError.http(http.statusCode) }
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let gh = try decoder.decode(GitHubRelease.self, from: data)
        guard gh.draft != true, gh.prerelease != true else { return nil }
        let dmg = gh.assets.first { $0.name.lowercased().hasSuffix(".dmg") }
        return Release(version: AppVersion.clean(gh.tag_name), notes: gh.body ?? "", published: gh.published_at,
                       page: gh.html_url, download: dmg?.browser_download_url, size: dmg?.size ?? 0)
    }

    private struct GitHubRelease: Decodable {
        struct Asset: Decodable {
            var name: String
            var browser_download_url: URL
            var size: Int64
        }
        var tag_name: String
        var body: String?
        var html_url: URL
        var published_at: Date?
        var draft: Bool?
        var prerelease: Bool?
        var assets: [Asset]
    }

    // MARK: Installing

    func install() {
        guard let release, !isInstalling else { return }
        guard let url = release.download else {
            phase = .failed(UpdateError.noDownload.errorDescription ?? "")
            return
        }
        received = 0
        expected = release.size
        phase = .downloading
        work = Task {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("SweepUpdate-\(UUID().uuidString)")
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let dmg = try await Downloader.fetch(url, to: dir.appendingPathComponent("Sweep-\(release.version).dmg")) { got, total in
                    Task { @MainActor in
                        self.received = got
                        if total > 0 { self.expected = total }
                    }
                }
                let size = (try? dmg.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
                if release.size > 0 && size != release.size { throw UpdateError.badDownload }
                received = size
                try Task.checkCancellation()
                phase = .verifying
                let staged = try await Task.detached(priority: .userInitiated) {
                    try Installer.prepare(dmg: dmg, version: release.version)
                }.value
                phase = .installing
                try await Task.detached(priority: .userInitiated) { try Installer.swap(staged) }.value
                try? FileManager.default.removeItem(at: dir)
                phase = .restarting
                try? await Task.sleep(for: .milliseconds(800))
                Disk.relaunch()
            } catch is CancellationError {
                try? FileManager.default.removeItem(at: dir)
                phase = .available
            } catch {
                try? FileManager.default.removeItem(at: dir)
                phase = .failed(Self.message(error))
            }
        }
    }

    func cancel() {
        guard phase == .downloading else { return }
        work?.cancel()
        work = nil
        phase = .available
    }

    func later() {
        guard !isInstalling else { return }
        showSheet = false
        if case .failed = phase { phase = .available }
    }

    func skip() {
        guard let release, !isInstalling else { return }
        skipped = release.version
        Prefs.updateSkipped = release.version
        showSheet = false
    }

    // MARK: Helpers

    private static var mainWindowVisible: Bool {
        NSApp.windows.contains { $0.isVisible && $0.canBecomeMain }
    }

    private static func message(_ error: Error) -> String {
        if let e = error as? UpdateError { return e.errorDescription ?? "Update failed." }
        if let e = error as? URLError {
            switch e.code {
            case .notConnectedToInternet, .networkConnectionLost: return "You're offline. Check your connection and try again."
            case .timedOut: return "GitHub didn't answer in time. Try again."
            default: break
            }
        }
        if error is DecodingError { return "GitHub sent a release Sweep couldn't read." }
        return error.localizedDescription
    }
}

// MARK: - Download with progress

private final class Downloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let target: URL
    private let progress: @Sendable (Int64, Int64) -> Void
    private var continuation: CheckedContinuation<URL, Error>?
    private let lock = NSLock()

    private init(target: URL, progress: @escaping @Sendable (Int64, Int64) -> Void) {
        self.target = target
        self.progress = progress
    }

    static func fetch(_ url: URL, to target: URL, progress: @escaping @Sendable (Int64, Int64) -> Void) async throws -> URL {
        let d = Downloader(target: target, progress: progress)
        let session = URLSession(configuration: .ephemeral, delegate: d, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        req.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
        req.setValue("Sweep/\(AppVersion.current)", forHTTPHeaderField: "User-Agent")
        let task = session.downloadTask(with: req)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { c in
                d.lock.withLock { d.continuation = c }
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        progress(totalBytesWritten, totalBytesExpectedToWrite)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            finish(.failure(UpdateError.http(http.statusCode)))
            return
        }
        do {
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.moveItem(at: location, to: target)
            finish(.success(target))
        } catch {
            finish(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            finish(.failure((error as? URLError)?.code == .cancelled ? CancellationError() : error))
        } else {
            finish(.failure(UpdateError.badDownload)) // no-op once the file was delivered
        }
    }

    private func finish(_ result: Result<URL, Error>) {
        let c = lock.withLock { () -> CheckedContinuation<URL, Error>? in
            defer { continuation = nil }
            return continuation
        }
        c?.resume(with: result)
    }
}

// MARK: - Verify and swap

enum Installer {
    struct Staged: Sendable {
        var staged: URL
        var destination: URL
    }

    /// Mounts the disk image, checks the app in it and copies it next to the running app.
    static func prepare(dmg: URL, version: String) throws -> Staged {
        let destination = Bundle.main.bundleURL
        let parent = destination.deletingLastPathComponent()
        if destination.path.contains("/AppTranslocation/")
            || (try? destination.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) == true {
            throw UpdateError.translocated
        }
        guard FileManager.default.isWritableFile(atPath: parent.path) else {
            throw UpdateError.notWritable(FS.pretty(parent.path))
        }

        let mount = try attach(dmg)
        defer { detach(mount) }
        let apps = (try? FileManager.default.contentsOfDirectory(at: mount, includingPropertiesForKeys: nil)) ?? []
        guard let app = apps.first(where: { $0.lastPathComponent == "Sweep.app" }) ?? apps.first(where: { $0.pathExtension == "app" })
        else { throw UpdateError.noApp }
        try verify(app)
        try checkVersion(app, expected: version)

        let staged = parent.appendingPathComponent(".Sweep-update-\(UUID().uuidString.prefix(8)).app")
        do {
            _ = try run("/usr/bin/ditto", [app.path, staged.path])
            try verify(staged)
        } catch {
            try? FileManager.default.removeItem(at: staged)
            throw error
        }
        return Staged(staged: staged, destination: destination)
    }

    /// Puts the new bundle where the running one is. The running process keeps its files open,
    /// so this is safe until it quits.
    static func swap(_ s: Staged) throws {
        let fm = FileManager.default
        let old = s.destination.deletingLastPathComponent().appendingPathComponent(".Sweep-old-\(UUID().uuidString.prefix(8)).app")
        do {
            try fm.moveItem(at: s.destination, to: old)
        } catch {
            try? fm.removeItem(at: s.staged)
            // The folder is writable (prepare checked), so a refusal here is macOS protecting
            // the app bundle: App Management.
            if (error as NSError).code == NSFileWriteNoPermissionError { throw UpdateError.blocked }
            throw UpdateError.notWritable(FS.pretty(s.destination.deletingLastPathComponent().path))
        }
        do {
            try fm.moveItem(at: s.staged, to: s.destination)
        } catch {
            try? fm.moveItem(at: old, to: s.destination)
            try? fm.removeItem(at: s.staged)
            throw error
        }
        try? fm.removeItem(at: old)
        LSRegisterURL(s.destination as CFURL, true)
    }

    /// A valid signature for this bundle ID, made with the release certificate pinned in
    /// Info.plist. The same requirement macOS uses for Full Disk Access, so permissions carry over.
    static func verify(_ app: URL) throws {
        var code: SecStaticCode?
        guard let certificate = Updater.certificate,
              SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else {
            throw UpdateError.signature
        }
        let id = Bundle.main.bundleIdentifier ?? "io.github.markodevcic.Sweep"
        let text = "identifier \"\(id)\" and certificate leaf = H\"\(certificate)\""
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess, let requirement else {
            throw UpdateError.signature
        }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        guard SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess else {
            throw UpdateError.signature
        }
    }

    /// The app in the image must be the release's version and newer than this one.
    private static func checkVersion(_ app: URL, expected: String) throws {
        let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")) as? [String: Any]
        let id = info?["CFBundleIdentifier"] as? String
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        guard id == Bundle.main.bundleIdentifier else { throw UpdateError.noApp }
        guard AppVersion.isNewer(version, than: AppVersion.current),
              AppVersion.clean(version) == AppVersion.clean(expected) else {
            throw UpdateError.notNewer(version)
        }
    }

    private static func attach(_ dmg: URL) throws -> URL {
        let out = try run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-noautoopen", "-readonly",
                                              "-mountrandom", NSTemporaryDirectory(), "-plist", dmg.path])
        guard let plist = try? PropertyListSerialization.propertyList(from: out, format: nil) as? [String: Any],
              let entities = plist["system-entities"] as? [[String: Any]],
              let point = entities.compactMap({ $0["mount-point"] as? String }).first
        else { throw UpdateError.mount }
        return URL(fileURLWithPath: point)
    }

    private static func detach(_ mount: URL) {
        if (try? run("/usr/bin/hdiutil", ["detach", "-quiet", mount.path])) == nil {
            _ = try? run("/usr/bin/hdiutil", ["detach", "-quiet", "-force", mount.path])
        }
    }

    @discardableResult
    private static func run(_ tool: String, _ args: [String]) throws -> Data {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        p.standardInput = FileHandle.nullDevice
        try p.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        let errData = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else {
            let msg = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw NSError(domain: "Sweep.Installer", code: Int(p.terminationStatus),
                          userInfo: [NSLocalizedDescriptionKey: msg.isEmpty ? "\((tool as NSString).lastPathComponent) failed." : msg])
        }
        return data
    }
}
