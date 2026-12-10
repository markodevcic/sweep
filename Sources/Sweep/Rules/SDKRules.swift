import Foundation

/// Toolchain versions no project references: FVM Flutter versions, stray Flutter installs,
/// Android NDKs and system images, nvm / pyenv / rustup versions.
struct SDKRule: ScanRule {
    let category = CategoryID.sdks

    func scan(_ ctx: ScanContext) async -> [CleanupItem] {
        var items: [CleanupItem] = []
        items += await fvm(ctx)
        items += await strayFlutter(ctx)
        items += await android(ctx)
        items += await versionManagers(ctx)
        return items
    }

    // MARK: Flutter

    private func fvm(_ ctx: ScanContext) async -> [CleanupItem] {
        var cacheDirs = ["~/fvm/versions", "~/.fvm/versions"].map(FS.expand)
        if let env = ProcessInfo.processInfo.environment["FVM_CACHE_PATH"] { cacheDirs.append(env + "/versions") }
        let versions = cacheDirs.flatMap(FS.children).filter(FS.isDir)
        guard !versions.isEmpty else { return [] }

        var used = Set<String>()
        for d in await ctx.projects.dirs() {
            if d.names.contains(".fvmrc"), let s = FS.read(d.path + "/.fvmrc"), let v = jsonString(s, key: "flutter") { used.insert(v) }
            if d.names.contains(".fvm"), let s = FS.read(d.path + "/.fvm/fvm_config.json"), let v = jsonString(s, key: "flutterSdkVersion") { used.insert(v) }
        }
        for link in ["~/fvm/default", "~/.fvm/default"].map(FS.expand) {
            if let target = try? FS.fm.destinationOfSymbolicLink(atPath: link) { used.insert((target as NSString).lastPathComponent) }
        }
        var items: [CleanupItem] = []
        for v in versions {
            let name = (v as NSString).lastPathComponent
            guard !used.contains(name) else { continue }
            if let item = await pathItem(v, category: .sdks, title: "Flutter \(name) (FVM)",
                                         note: "No project's .fvmrc uses it and it is not the global version",
                                         risk: .review, ctx: ctx) { items.append(item) }
        }
        return items
    }

    private func strayFlutter(_ ctx: ScanContext) async -> [CleanupItem] {
        let candidates = ["~/Development/flutter", "~/development/flutter", "~/flutter", "~/sdk/flutter", "~/Developer/flutter"]
            .map(FS.expand).filter { FS.exists($0 + "/bin/flutter") }
        guard !candidates.isEmpty else { return [] }
        let path = await loginPath()
        var items: [CleanupItem] = []
        for c in candidates where !path.contains(c + "/bin") {
            if let item = await pathItem(c, category: .sdks, title: FS.pretty(c),
                                         note: "A Flutter SDK that is not on your PATH", risk: .review, ctx: ctx) { items.append(item) }
        }
        return items
    }

    // MARK: Android

    private func android(_ ctx: ScanContext) async -> [CleanupItem] {
        let sdk = ProcessInfo.processInfo.environment["ANDROID_HOME"] ?? FS.home + "/Library/Android/sdk"
        guard FS.isDir(sdk) else { return [] }
        var items: [CleanupItem] = []

        // NDKs: keep the newest and any version a project pins with ndkVersion.
        var pinned = Set<String>()
        for d in await ctx.projects.dirs() {
            for f in ["build.gradle", "build.gradle.kts"] where d.names.contains(f) {
                if let s = FS.read(d.path + "/" + f), let r = s.range(of: #"ndkVersion\s*=?\s*["']([0-9.]+)["']"#, options: .regularExpression) {
                    let m = String(s[r])
                    if let v = m.split(whereSeparator: { $0 == "\"" || $0 == "'" }).dropFirst().first { pinned.insert(String(v)) }
                }
            }
        }
        let ndks = FS.children(sdk + "/ndk").filter(FS.isDir).sorted { versionLess(($0 as NSString).lastPathComponent, ($1 as NSString).lastPathComponent) }
        for n in ndks.dropLast() {
            let v = (n as NSString).lastPathComponent
            guard !pinned.contains(v) else { continue }
            if let item = await pathItem(n, category: .sdks, title: "Android NDK \(v)",
                                         note: "A newer NDK is installed and no project pins this one", risk: .review, ctx: ctx) { items.append(item) }
        }

        // System images no emulator uses.
        let avdDir = FS.home + "/.android/avd"
        var usedImages = Set<String>()
        for ini in FS.children(avdDir) where ini.hasSuffix(".avd") {
            if let cfg = FS.read(ini + "/config.ini") {
                for line in cfg.split(separator: "\n") where line.hasPrefix("image.sysdir.1") {
                    let rel = line.split(separator: "=", maxSplits: 1).last.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
                    usedImages.insert((sdk + "/" + rel).trimmingCharacters(in: CharacterSet(charactersIn: "/")).replacingOccurrences(of: "//", with: "/"))
                }
            }
        }
        for api in FS.children(sdk + "/system-images") {
            for tag in FS.children(api) {
                for abi in FS.children(tag) where FS.isDir(abi) {
                    let key = abi.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                    guard !usedImages.contains(key) else { continue }
                    let title = "System image · \((api as NSString).lastPathComponent) \((tag as NSString).lastPathComponent)"
                    if let item = await pathItem(abi, category: .sdks, title: title, note: "No emulator uses it",
                                                 risk: .review, minSize: 50_000_000, ctx: ctx) { items.append(item) }
                }
            }
        }

        // Emulators themselves.
        for avd in FS.children(avdDir) where avd.hasSuffix(".avd") {
            let name = ((avd as NSString).lastPathComponent as NSString).deletingPathExtension
            guard var item = await pathItem(avd, category: .simulators, title: "Android emulator · \(name.replacingOccurrences(of: "_", with: " "))",
                                            note: "The emulator and its data are removed", risk: .review, ctx: ctx) else { continue }
            item.action = .paths([avd, avdDir + "/\(name).ini"])
            item.autoSelect = false
            if await Apps.processRunning("-avd \(name)") { item.blockedReason = "Running" }
            items.append(item)
        }
        return items
    }

    // MARK: nvm, pyenv, rustup

    private func versionManagers(_ ctx: ScanContext) async -> [CleanupItem] {
        var items: [CleanupItem] = []
        let nvm = FS.home + "/.nvm/versions/node"
        if FS.isDir(nvm) {
            let def = FS.read(FS.home + "/.nvm/alias/default")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let all = FS.children(nvm).sorted { versionLess(($0 as NSString).lastPathComponent, ($1 as NSString).lastPathComponent) }
            for v in all.dropLast() {
                let name = (v as NSString).lastPathComponent
                if !def.isEmpty && name.hasPrefix(def.hasPrefix("v") ? def : "v" + def) { continue }
                if let item = await pathItem(v, category: .sdks, title: "Node \(name) (nvm)", note: "Not your default Node version",
                                             risk: .review, ctx: ctx) { items.append(item) }
            }
        }
        let pyenv = FS.home + "/.pyenv/versions"
        if FS.isDir(pyenv) {
            let global = FS.read(FS.home + "/.pyenv/version")?.split(separator: "\n").map(String.init) ?? []
            for v in FS.children(pyenv) where !global.contains((v as NSString).lastPathComponent) {
                if let item = await pathItem(v, category: .sdks, title: "Python \((v as NSString).lastPathComponent) (pyenv)",
                                             note: "Not your global Python version", risk: .review, ctx: ctx) { items.append(item) }
            }
        }
        let rustup = FS.home + "/.rustup/toolchains"
        if FS.isDir(rustup), Shell.which("rustup") != nil {
            let def = await Shell.run("rustup", ["default"]).out.split(separator: " ").first.map(String.init) ?? ""
            for t in FS.children(rustup) where (t as NSString).lastPathComponent != def {
                let name = (t as NSString).lastPathComponent
                if let item = await pathItem(t, category: .sdks, title: "Rust \(name)", note: "Not your default toolchain",
                                             risk: .review, ctx: ctx) {
                    var i = item
                    i.action = .commands([ShellCommand(tool: "rustup", args: ["toolchain", "uninstall", name])])
                    items.append(i)
                }
            }
        }
        return items
    }

    // MARK: Helpers

    private func jsonString(_ json: String, key: String) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] else { return nil }
        return obj[key] as? String
    }

    private func loginPath() async -> String {
        await Shell.run("/bin/zsh", ["-lic", "echo $PATH"], timeout: 10).out
    }
}

/// Compares "28.2.13676358" style versions numerically.
func versionLess(_ a: String, _ b: String) -> Bool {
    let pa = a.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
    let pb = b.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
    for (x, y) in zip(pa, pb) where x != y { return x < y }
    return pa.count < pb.count
}

/// Editors keep every old extension version until they get around to deleting it.
struct EditorExtensionsRule: ScanRule {
    let category = CategoryID.ides

    func scan(_ ctx: ScanContext) async -> [CleanupItem] {
        var items: [CleanupItem] = []
        for (editor, dir) in [("VS Code", "~/.vscode/extensions"), ("Cursor", "~/.cursor/extensions"), ("Windsurf", "~/.windsurf/extensions")] {
            let root = FS.expand(dir)
            guard FS.isDir(root) else { continue }
            var byID: [String: [(version: String, path: String)]] = [:]
            for p in FS.children(root) where FS.isDir(p) {
                let name = (p as NSString).lastPathComponent
                // publisher.extension-1.2.3 or publisher.extension-1.2.3-darwin-arm64
                guard let r = name.range(of: #"-\d+\.\d+\.\d+"#, options: .regularExpression) else { continue }
                let id = String(name[..<r.lowerBound])
                let version = String(name[r].dropFirst())
                byID[id, default: []].append((version, p))
            }
            let old = byID.values.flatMap { list in
                list.sorted { versionLess($0.version, $1.version) }.dropLast().map(\.path)
            }
            guard !old.isEmpty else { continue }
            old.forEach(ctx.report)
            let total = await FS.sizes(old).values.reduce(0, +)
            guard total > 10_000_000 else { continue }
            items.append(CleanupItem(id: "ext:\(root)", category: .ides, title: "\(editor) · \(old.count) outdated extension versions",
                                     note: "Newer versions of the same extensions are installed", location: FS.pretty(root),
                                     size: total, risk: .safe, lastUsed: old.compactMap(FS.modified).max(), action: .paths(old)))
        }
        return items
    }
}
