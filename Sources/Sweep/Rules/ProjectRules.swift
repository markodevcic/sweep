import Foundation

/// Walks the project roots once and remembers every folder that looks like a project, plus git repos.
actor ProjectIndex {
    struct Dir {
        let path: String
        let names: Set<String>
    }

    let roots: [String]
    private var cached: [Dir]?

    init(roots: [String]) { self.roots = roots }

    /// Folders we never walk into: build output, dependencies, VCS data.
    static let skip: Set<String> = [
        "node_modules", ".git", "build", "target", "Pods", ".dart_tool", ".build", "DerivedData", ".gradle", ".venv", "venv",
        "dist", ".next", ".nuxt", ".turbo", "vendor", "obj", "bin", "Library", "Intermediate", "DerivedDataCache", ".stack-work",
        "_build", "deps", ".terraform", "zig-cache", ".zig-cache", "zig-out", "__pycache__", ".tox", ".cxx", "cmake-build-debug",
        "cmake-build-release", "dist-newstyle", ".svelte-kit", ".angular", ".expo", ".output", "Carthage"
    ]
    /// Hidden folders that can hold projects (Claude Code and other agents keep worktrees there).
    static let hiddenAllowed: Set<String> = [".claude", ".worktrees", "worktrees"]

    func dirs() -> [Dir] {
        if let cached { return cached }
        var out: [Dir] = []
        var queue: [(String, Int)] = roots.map { (FS.expand($0), 0) }
        let maxDepth = 7
        while !queue.isEmpty {
            let (path, depth) = queue.removeFirst()
            guard let names = try? FS.fm.contentsOfDirectory(atPath: path) else { continue }
            out.append(Dir(path: path, names: Set(names)))
            guard depth < maxDepth else { continue }
            for n in names {
                if Self.skip.contains(n) { continue }
                if n.hasPrefix(".") && !Self.hiddenAllowed.contains(n) { continue }
                if n.hasSuffix(".app") || n.hasSuffix(".xcodeproj") || n.hasSuffix(".xcworkspace") { continue }
                let child = (path as NSString).appendingPathComponent(n)
                if FS.isDir(child) && !FS.isSymlink(child) { queue.append((child, depth + 1)) }
            }
        }
        cached = out
        return out
    }

    func gitRepos() -> [String] {
        dirs().filter { $0.names.contains(".git") && FS.isDir($0.path + "/.git") }.map(\.path)
    }
}

/// "If a folder contains one of `markers`, then these sub-folders are build output."
struct ArtifactDef {
    var ecosystem: String
    var markers: [String]
    var dirs: [String]
    var note: String
    var risk: Risk = .safe
}

enum ProjectCatalog {
    static let defs: [ArtifactDef] = [
        ArtifactDef(ecosystem: "Node", markers: ["package.json"],
                    dirs: ["node_modules", ".next", ".nuxt", ".turbo", ".parcel-cache", ".svelte-kit", ".angular", ".expo", ".output", ".docusaurus", ".vercel/output"],
                    note: "npm / yarn / pnpm install restores it"),
        ArtifactDef(ecosystem: "Flutter", markers: ["pubspec.yaml"], dirs: ["build", ".dart_tool"],
                    note: "flutter pub get and the next build restore it"),
        ArtifactDef(ecosystem: "Rust", markers: ["Cargo.toml"], dirs: ["target"], note: "cargo build recompiles it"),
        ArtifactDef(ecosystem: "SwiftPM", markers: ["Package.swift"], dirs: [".build", ".swiftpm/xcode"], note: "swift build recompiles it"),
        ArtifactDef(ecosystem: "Xcode", markers: ["*.xcodeproj"], dirs: ["build"], note: "Rebuilt by the next Xcode build"),
        ArtifactDef(ecosystem: "CocoaPods", markers: ["Podfile"], dirs: ["Pods"], note: "pod install restores it"),
        ArtifactDef(ecosystem: "Gradle", markers: ["build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts"],
                    dirs: ["build", ".gradle", ".cxx", ".externalNativeBuild"], note: "Rebuilt by the next Gradle build"),
        ArtifactDef(ecosystem: "Maven", markers: ["pom.xml"], dirs: ["target"], note: "mvn package rebuilds it"),
        ArtifactDef(ecosystem: ".NET", markers: ["*.csproj", "*.fsproj", "*.vbproj"], dirs: ["bin", "obj"], note: "dotnet build rebuilds it"),
        ArtifactDef(ecosystem: "Python", markers: ["pyproject.toml", "setup.py", "setup.cfg", "requirements.txt", "Pipfile"],
                    dirs: [".tox", ".nox", ".pytest_cache", ".mypy_cache", ".ruff_cache", "__pycache__"], note: "Recreated by your tools"),
        ArtifactDef(ecosystem: "Python", markers: ["pyproject.toml", "setup.py", "requirements.txt", "Pipfile"],
                    dirs: [".venv", "venv"], note: "Recreate the virtualenv and reinstall packages", risk: .review),
        ArtifactDef(ecosystem: "CMake", markers: ["CMakeLists.txt"], dirs: ["build", "cmake-build-debug", "cmake-build-release"], note: "cmake --build rebuilds it"),
        ArtifactDef(ecosystem: "Elixir", markers: ["mix.exs"], dirs: ["_build", "deps"], note: "mix deps.get and compile restore it"),
        ArtifactDef(ecosystem: "Haskell", markers: ["stack.yaml"], dirs: [".stack-work"], note: "stack build rebuilds it"),
        ArtifactDef(ecosystem: "Haskell", markers: ["cabal.project", "*.cabal"], dirs: ["dist-newstyle"], note: "cabal build rebuilds it"),
        ArtifactDef(ecosystem: "Zig", markers: ["build.zig"], dirs: ["zig-cache", ".zig-cache", "zig-out"], note: "zig build rebuilds it"),
        ArtifactDef(ecosystem: "Terraform", markers: ["*.tf"], dirs: [".terraform"], note: "terraform init downloads providers again"),
        ArtifactDef(ecosystem: "Ruby", markers: ["Gemfile"], dirs: ["vendor/bundle", "tmp/cache"], note: "bundle install restores it", risk: .review),
        ArtifactDef(ecosystem: "PHP", markers: ["composer.json"], dirs: ["vendor"], note: "composer install restores it", risk: .review),
        ArtifactDef(ecosystem: "Unity", markers: ["Assets"], dirs: ["Library", "Temp", "Obj"], note: "Unity reimports assets (can take a while)", risk: .review),
        ArtifactDef(ecosystem: "Unreal", markers: ["*.uproject"], dirs: ["Intermediate", "DerivedDataCache", "Saved/Logs"], note: "Unreal rebuilds it on open", risk: .review)
    ]

    static func matches(_ def: ArtifactDef, _ names: Set<String>, path: String) -> Bool {
        // Unity needs a stronger signal than an Assets folder.
        if def.ecosystem == "Unity" { return names.contains("Assets") && FS.exists(path + "/ProjectSettings/ProjectVersion.txt") }
        return def.markers.contains { m in
            m.contains("*") ? names.contains { Glob.matches(m, $0) } : names.contains(m)
        }
    }
}

struct ProjectArtifactsRule: ScanRule {
    let category = CategoryID.projects

    func scan(_ ctx: ScanContext) async -> [CleanupItem] {
        let dirs = await ctx.projects.dirs()
        var found: [(path: String, project: String, def: ArtifactDef)] = []
        var seen = Set<String>()
        for d in dirs {
            for def in ProjectCatalog.defs where ProjectCatalog.matches(def, d.names, path: d.path) {
                for sub in def.dirs {
                    let p = (d.path as NSString).appendingPathComponent(sub)
                    guard !seen.contains(p), FS.isDir(p), !FS.isSymlink(p) else { continue }
                    seen.insert(p)
                    found.append((p, d.path, def))
                }
            }
        }
        for f in found { ctx.report(f.path) }
        let sizes = await FS.sizes(found.map(\.path), concurrency: 8)
        let inactive = TimeInterval(ctx.settings.inactiveDays * 86400)
        return found.compactMap { f in
            let size = sizes[f.path] ?? 0
            guard size >= 5_000_000 else { return nil }
            let projectName = relativeProjectName(f.project, roots: ctx.settings.projectRoots)
            let sub = String(f.path.dropFirst(f.project.count + 1))
            let used = FS.modified(f.path)
            let active = used.map { Date().timeIntervalSince($0) < inactive } ?? false
            return CleanupItem(id: "proj:\(f.path)", category: .projects, title: "\(projectName) / \(sub)",
                               note: "\(f.def.ecosystem) · \(f.def.note)" + (active ? " · active project" : ""),
                               location: FS.pretty(f.path), size: size, risk: f.def.risk, lastUsed: used,
                               preset: f.def.risk == .safe ? .buildFolders : nil, action: .paths([f.path]),
                               autoSelect: !active)
        }
    }

    private func relativeProjectName(_ project: String, roots: [String]) -> String {
        for r in roots.map(FS.expand) where project.hasPrefix(r + "/") {
            return String(project.dropFirst(r.count + 1))
        }
        return (project as NSString).lastPathComponent
    }
}

/// Extra git worktrees: offered when their branch is merged and they have no local changes.
struct WorktreeRule: ScanRule {
    let category = CategoryID.worktrees

    func scan(_ ctx: ScanContext) async -> [CleanupItem] {
        guard Shell.which("git") != nil else { return [] }
        var items: [CleanupItem] = []
        for repo in await ctx.projects.gitRepos() {
            ctx.report(repo)
            let list = await Shell.run("git", ["-C", repo, "worktree", "list", "--porcelain"])
            guard list.ok else { continue }
            let blocks = list.out.components(separatedBy: "\n\n").filter { !$0.isEmpty }
            guard blocks.count > 1 else { continue }
            let bases = await baseBranches(repo)
            for block in blocks.dropFirst() {
                var path = "", branch: String?
                for line in block.split(separator: "\n") {
                    if line.hasPrefix("worktree ") { path = String(line.dropFirst(9)) }
                    if line.hasPrefix("branch refs/heads/") { branch = String(line.dropFirst(18)) }
                }
                guard !path.isEmpty, FS.exists(path) else { continue }
                ctx.report(path)
                let dirty = await Shell.run("git", ["-C", path, "status", "--porcelain"]).out
                    .split(separator: "\n").filter { !$0.isEmpty }.count
                var base: String? = bases.first
                var merged = false
                if let branch {
                    for b in bases where b != branch {
                        if await Shell.run("git", ["-C", repo, "merge-base", "--is-ancestor", branch, b]).ok {
                            merged = true; base = b; break
                        }
                    }
                }
                let size = await FS.size(path)
                var cmds = [ShellCommand(tool: "git", args: ["-C", repo, "worktree", "remove", path])]
                if merged, let branch { cmds.append(ShellCommand(tool: "git", args: ["-C", repo, "branch", "-d", branch])) }
                let name = (repo as NSString).lastPathComponent
                var item = CleanupItem(id: "wt:\(path)", category: .worktrees,
                                       title: "\(name) · \(branch ?? (path as NSString).lastPathComponent)",
                                       note: merged ? "Merged into \(base ?? "base") · git worktree remove + delete branch"
                                                    : "Not merged into \(base ?? "base") · the branch is kept",
                                       location: FS.pretty(path), size: size, risk: merged ? .review : .caution,
                                       lastUsed: FS.modified(path), action: .commands(cmds), autoSelect: false)
                if dirty > 0 { item.blockedReason = "\(dirty) uncommitted change\(dirty == 1 ? "" : "s")" }
                items.append(item)
            }
        }
        return items
    }

    /// Branches that count as "merged into": the remote default plus the usual long-lived ones.
    private func baseBranches(_ repo: String) async -> [String] {
        var out: [String] = []
        let head = await Shell.run("git", ["-C", repo, "symbolic-ref", "--short", "refs/remotes/origin/HEAD"])
        if head.ok { out.append(head.out.trimmingCharacters(in: .whitespacesAndNewlines)) }
        for b in ["develop", "main", "master", "origin/develop", "origin/main", "origin/master"] where !out.contains(b) {
            if await Shell.run("git", ["-C", repo, "rev-parse", "--verify", "--quiet", b]).ok { out.append(b) }
        }
        return out
    }
}
