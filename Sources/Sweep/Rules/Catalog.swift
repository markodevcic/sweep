import Foundation

/// A declarative rule: "this path is a cache of that tool". Built-in entries live in `Catalog.builtIn`;
/// users can add their own in ~/Library/Application Support/Sweep/rules.json with the same fields.
struct PathDef: Codable {
    var id: String
    var category: CategoryID
    var title: String
    /// Paths, `~` and `*` allowed.
    var paths: [String]
    var note: String
    var risk: Risk?
    var preset: Preset?
    /// Empty the folder but keep it.
    var keepFolder: Bool?
    /// One item per matched path instead of one item for all of them.
    var perMatch: Bool?
    /// Preferred over deleting files when the tool is installed (e.g. `go clean -cache`).
    var command: ShellCommand?
    /// Apps to quit before cleaning.
    var quitBundleIDs: [String]?
    /// `pgrep -f` pattern; when it matches, the item gets a warning.
    var busyProcess: String?
    var busyWarning: String?
    var minSizeMB: Int?
}

enum Catalog {
    static func def(_ id: String, _ cat: CategoryID, _ title: String, _ paths: [String], _ note: String,
                    risk: Risk = .safe, preset: Preset? = nil, keep: Bool = false, each: Bool = false,
                    cmd: ShellCommand? = nil, quit: [String]? = nil, busy: String? = nil, busyWarning: String? = nil,
                    min: Int? = nil) -> PathDef {
        PathDef(id: id, category: cat, title: title, paths: paths, note: note, risk: risk, preset: preset,
                keepFolder: keep, perMatch: each, command: cmd, quitBundleIDs: quit, busyProcess: busy,
                busyWarning: busyWarning, minSizeMB: min)
    }

    static let builtIn: [PathDef] = [
        // MARK: Package managers & build tools
        def("npm", .devTools, "npm cache", ["~/.npm/_cacache"], "Packages are downloaded again on install", preset: .toolCaches),
        def("yarn", .devTools, "Yarn cache", ["~/Library/Caches/Yarn", "~/.yarn/berry/cache"], "Packages are downloaded again on install", preset: .toolCaches),
        def("pnpm", .devTools, "pnpm store", ["~/Library/pnpm/store"], "Unreferenced packages are pruned", preset: .toolCaches,
            cmd: ShellCommand(tool: "pnpm", args: ["store", "prune"])),
        def("bun", .devTools, "Bun cache", ["~/.bun/install/cache"], "Packages are downloaded again on install", preset: .toolCaches),
        def("deno", .devTools, "Deno cache", ["~/Library/Caches/deno"], "Modules are downloaded again", preset: .toolCaches),
        def("node-gyp", .devTools, "node-gyp headers", ["~/Library/Caches/node-gyp"], "Downloaded again for native modules", preset: .toolCaches),
        def("electron", .devTools, "Electron downloads", ["~/Library/Caches/electron", "~/Library/Caches/electron-builder"], "Downloaded again on the next build", preset: .toolCaches),
        def("typescript", .devTools, "TypeScript typings cache", ["~/Library/Caches/typescript"], "Recreated by your editor", preset: .toolCaches),
        def("pip", .devTools, "pip cache", ["~/Library/Caches/pip"], "Wheels are downloaded again", preset: .toolCaches),
        def("uv", .devTools, "uv cache", ["~/.cache/uv", "~/Library/Caches/uv"], "Packages are downloaded again", preset: .toolCaches,
            cmd: ShellCommand(tool: "uv", args: ["cache", "clean"])),
        def("poetry", .devTools, "Poetry cache", ["~/Library/Caches/pypoetry"], "Packages are downloaded again", preset: .toolCaches),
        def("conda", .devTools, "Conda package cache", ["~/miniconda3/pkgs", "~/anaconda3/pkgs", "~/miniforge3/pkgs", "~/opt/miniconda3/pkgs", "~/opt/anaconda3/pkgs"],
            "Unused packages and tarballs", preset: .toolCaches, cmd: ShellCommand(tool: "conda", args: ["clean", "--all", "--yes"])),
        def("gradle", .devTools, "Gradle caches", ["~/.gradle/caches"], "Downloaded again on the next Gradle build", preset: .toolCaches,
            busy: "GradleDaemon", busyWarning: "Gradle daemon running"),
        def("maven", .devTools, "Maven repository", ["~/.m2/repository"], "Dependencies are downloaded again", preset: .toolCaches),
        def("cargo", .devTools, "Cargo registry", ["~/.cargo/registry/cache", "~/.cargo/registry/src", "~/.cargo/git/checkouts"],
            "Crates are downloaded again", preset: .toolCaches),
        def("go-build", .devTools, "Go build cache", ["~/Library/Caches/go-build"], "Rebuilt on the next go build", preset: .toolCaches,
            cmd: ShellCommand(tool: "go", args: ["clean", "-cache"])),
        def("go-mod", .devTools, "Go module cache", ["~/go/pkg/mod"], "Modules are downloaded again", preset: .toolCaches,
            cmd: ShellCommand(tool: "go", args: ["clean", "-modcache"])),
        def("cocoapods", .devTools, "CocoaPods cache", ["~/Library/Caches/CocoaPods"], "pod install downloads specs again", preset: .toolCaches),
        def("carthage", .devTools, "Carthage cache", ["~/Library/Caches/org.carthage.CarthageKit"], "Downloaded again on carthage update", preset: .toolCaches),
        def("swiftpm", .devTools, "SwiftPM cache", ["~/Library/Caches/org.swift.swiftpm", "~/Library/org.swift.swiftpm"], "Packages are fetched again", preset: .toolCaches),
        def("homebrew", .devTools, "Homebrew downloads", ["~/Library/Caches/Homebrew"], "Old bottles and downloads", preset: .toolCaches,
            cmd: ShellCommand(tool: "brew", args: ["cleanup", "-s", "--prune=all"])),
        def("nuget", .devTools, "NuGet packages", ["~/.nuget/packages"], "Restored on the next dotnet restore", preset: .toolCaches),
        def("composer", .devTools, "Composer cache", ["~/Library/Caches/composer", "~/.composer/cache"], "Packages are downloaded again", preset: .toolCaches),
        def("bundler", .devTools, "Bundler cache", ["~/.bundle/cache"], "Gems are downloaded again", preset: .toolCaches),
        def("pub", .devTools, "Dart pub cache", ["~/.pub-cache/hosted", "~/.pub-cache/git"], "flutter pub get downloads them again", preset: .toolCaches),
        def("ccache", .devTools, "ccache", ["~/Library/Caches/ccache", "~/.ccache"], "Compiles are slower until it warms up", preset: .toolCaches),
        def("sccache", .devTools, "sccache", ["~/Library/Caches/Mozilla.sccache"], "Compiles are slower until it warms up", preset: .toolCaches),
        def("bazel", .devTools, "Bazel output base", ["/private/var/tmp/_bazel_\(NSUserName())"], "Bazel rebuilds everything", risk: .review),
        def("playwright", .devTools, "Playwright browsers", ["~/Library/Caches/ms-playwright"], "npx playwright install downloads them again", risk: .review),
        def("puppeteer", .devTools, "Puppeteer browsers", ["~/.cache/puppeteer"], "Downloaded again on npm install", risk: .review),
        def("cypress", .devTools, "Cypress binaries", ["~/Library/Caches/Cypress"], "Downloaded again on npm install", risk: .review),
        def("gradle-dists", .sdks, "Gradle wrapper distributions", ["~/.gradle/wrapper/dists/*"], "Downloaded again by ./gradlew", risk: .review, each: true),

        // MARK: Xcode extras (DerivedData and DeviceSupport have their own rule)
        def("xcode-cache", .xcode, "Xcode caches", ["~/Library/Caches/com.apple.dt.Xcode"], "Recreated when Xcode starts", preset: .derivedData),
        def("xcode-docs", .xcode, "Documentation cache", ["~/Library/Developer/Xcode/DocumentationCache"], "Downloaded again when you open docs", preset: .derivedData),
        def("xcode-previews", .xcode, "SwiftUI previews", ["~/Library/Developer/Xcode/UserData/Previews"], "Rebuilt when previews run", preset: .derivedData),
        def("xcode-products", .xcode, "Built products", ["~/Library/Developer/Xcode/Products"], "Rebuilt on the next build", preset: .derivedData),
        def("xctest-devices", .xcode, "XCTest devices", ["~/Library/Developer/XCTestDevices"], "Created again by test runs", preset: .derivedData),
        def("xcode-archives", .xcode, "Archives", ["~/Library/Developer/Xcode/Archives/*"],
            "Needed to symbolicate crashes of shipped builds", risk: .caution, each: true),

        // MARK: IDEs & editors
        def("vscode-cache", .ides, "VS Code caches", ["~/Library/Application Support/Code/Cache", "~/Library/Application Support/Code/CachedData",
                                                     "~/Library/Application Support/Code/CachedExtensionVSIXs", "~/Library/Application Support/Code/Code Cache",
                                                     "~/Library/Application Support/Code/GPUCache", "~/Library/Application Support/Code/logs"],
            "Recreated when VS Code starts", preset: .appCaches),
        def("cursor-cache", .ides, "Cursor caches", ["~/Library/Application Support/Cursor/Cache", "~/Library/Application Support/Cursor/CachedData",
                                                     "~/Library/Application Support/Cursor/Code Cache", "~/Library/Application Support/Cursor/GPUCache",
                                                     "~/Library/Application Support/Cursor/logs"], "Recreated when Cursor starts", preset: .appCaches),
        def("windsurf-cache", .ides, "Windsurf caches", ["~/Library/Application Support/Windsurf/Cache", "~/Library/Application Support/Windsurf/CachedData",
                                                         "~/Library/Application Support/Windsurf/Code Cache", "~/Library/Application Support/Windsurf/logs"],
            "Recreated when Windsurf starts", preset: .appCaches),
        def("vscode-ws", .ides, "VS Code workspace storage", ["~/Library/Application Support/Code/User/workspaceStorage"],
            "Per-project editor state, e.g. open tabs", risk: .review),
        def("jetbrains-cache", .ides, "JetBrains caches", ["~/Library/Caches/JetBrains/*"], "Indexes are rebuilt on the next open", preset: .appCaches, each: true),
        def("android-studio-cache", .ides, "Android Studio caches", ["~/Library/Caches/Google/AndroidStudio*"], "Indexes are rebuilt on the next open", preset: .appCaches, each: true),
        def("dart-server", .ides, "Dart analysis server cache", ["~/.dartServer"], "Rebuilt by the analyzer", preset: .appCaches),
        def("android-cache", .ides, "Android tools cache", ["~/.android/cache"], "Recreated by the SDK tools", preset: .appCaches),

        // MARK: AI tools
        def("hf", .aiTools, "Hugging Face model", ["~/.cache/huggingface/hub/models--*", "~/.cache/huggingface/hub/datasets--*"],
            "Downloaded again the next time it is loaded", risk: .review, each: true),
        def("lmstudio", .aiTools, "LM Studio model", ["~/.lmstudio/models/*/*", "~/.cache/lm-studio/models/*/*"],
            "Downloaded again from LM Studio", risk: .review, each: true),
        def("codex-sessions", .aiTools, "Codex chat history", ["~/.codex/sessions", "~/.codex/archived_sessions"],
            "Old Codex chats can no longer be opened", risk: .caution),
        def("codex-runtimes", .aiTools, "Codex runtimes", ["~/.cache/codex-runtimes"], "Downloaded again by Codex", risk: .review),
        def("claude-vm", .aiTools, "Claude VM bundle", ["~/Library/Application Support/Claude/vm_bundles"],
            "Downloaded again when Cowork needs it", risk: .review),
        def("claude-code-history", .aiTools, "Claude Code transcripts", ["~/.claude/projects"],
            "Past Claude Code sessions can no longer be resumed", risk: .caution),

        // MARK: Trash & logs
        def("logs", .trashLogs, "User logs", ["~/Library/Logs"], "Apps start new log files", preset: .logsTrash, keep: true),
        def("trash", .trashLogs, "Trash", ["~/.Trash"], "Emptied for good", preset: .logsTrash, keep: true)
    ]

    /// Built-in rules plus the user's own rules file.
    static func all() -> [PathDef] {
        builtIn + userDefs()
    }

    static var userRulesPath: String { FS.home + "/Library/Application Support/Sweep/rules.json" }

    static func userDefs() -> [PathDef] {
        guard let data = FS.fm.contents(atPath: userRulesPath) else { return [] }
        return (try? JSONDecoder().decode([PathDef].self, from: data)) ?? []
    }

    /// Every concrete path some catalog entry owns; generic rules skip these.
    static func claimedPaths() -> Set<String> {
        var s = Set<String>()
        for d in all() { for p in d.paths { Glob.expand(p).forEach { s.insert($0) } } }
        return s
    }
}

/// Runs all catalog entries of one category.
struct CatalogRule: ScanRule {
    let category: CategoryID
    let defs: [PathDef]

    func scan(_ ctx: ScanContext) async -> [CleanupItem] {
        var items: [CleanupItem] = []
        for d in defs {
            let matches = d.paths.flatMap(Glob.expand)
            guard !matches.isEmpty else { continue }
            var busy: String?
            if let p = d.busyProcess, await Apps.processRunning(p) { busy = d.busyWarning ?? "In use" }
            let command = d.command.flatMap { Shell.which($0.tool) != nil ? $0 : nil }
            let minSize = Int64(d.minSizeMB ?? 1) * 1_000_000
            let groups: [[String]] = (d.perMatch ?? false) ? matches.map { [$0] } : [matches]
            for paths in groups {
                for p in paths { ctx.report(p) }
                let sizes = await FS.sizes(paths)
                let total = sizes.values.reduce(0, +)
                guard total >= minSize else { continue }
                let title = (d.perMatch ?? false) ? "\(d.title) · \((paths[0] as NSString).lastPathComponent)" : d.title
                let action: CleanupAction = command.map { .commands([$0]) }
                    ?? ((d.keepFolder ?? false) ? .contents(paths) : .paths(paths))
                var item = CleanupItem(id: "\(d.id):\(paths[0])", category: d.category, title: title, note: d.note,
                                       location: command?.display ?? paths.map(FS.pretty).joined(separator: " · "),
                                       size: total, risk: d.risk ?? .safe,
                                       lastUsed: paths.compactMap(FS.modified).max(), preset: d.preset, action: action)
                item.warning = busy
                if !(d.perMatch ?? false) { item.source = d.id }
                if let ids = d.quitBundleIDs {
                    item.quitBundleIDs = ids.filter(Apps.isRunning)
                    if let id = item.quitBundleIDs.first { item.warning = "\(Apps.name(bundleID: id) ?? id) is running" }
                }
                items.append(item)
            }
        }
        return items
    }
}
