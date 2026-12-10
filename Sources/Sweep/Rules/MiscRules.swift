import Foundation

/// Docker (Desktop, OrbStack, Colima all use the docker CLI) and Podman.
struct ContainersRule: ScanRule {
    let category = CategoryID.containers

    func scan(_ ctx: ScanContext) async -> [CleanupItem] {
        var items: [CleanupItem] = []
        for engine in ["docker", "podman"] where Shell.which(engine) != nil {
            ctx.report("\(engine) system df")
            let info = await Shell.run(engine, ["info", "--format", "{{json .}}"], timeout: 10)
            guard info.ok else {
                if engine == "docker", let stopped = await stoppedDocker(ctx) { items.append(stopped) }
                continue
            }
            let df = await Shell.run(engine, ["system", "df", "--format", "{{json .}}"], timeout: 60)
            for row in parseRows(df.out) {
                let type = (row["Type"] as? String ?? "").lowercased()
                let reclaim = parseSize(row["Reclaimable"] as? String ?? row["RawReclaimable"].map { "\($0)B" } ?? "")
                guard reclaim > 20_000_000 else { continue }
                let name = engine == "docker" ? "Docker" : "Podman"
                switch type {
                case "build cache":
                    items.append(item(engine, "\(name) build cache", "Unused layers from past builds", reclaim, .safe, .containerCache,
                                      [engine, "builder", "prune", "-af"]))
                case "images":
                    items.append(item(engine, "\(name) unused images", "Images no container uses. Pulled or rebuilt when needed",
                                      reclaim, .review, nil, [engine, "image", "prune", "-af"]))
                case "containers":
                    items.append(item(engine, "\(name) stopped containers", "Stopped containers and their writable layers",
                                      reclaim, .review, nil, [engine, "container", "prune", "-f"]))
                case "local volumes", "volumes":
                    var v = item(engine, "\(name) unused volumes", "Volumes can hold database data. They cannot be restored.",
                                 reclaim, .caution, nil, [engine, "volume", "prune", "-af"])
                    v.autoSelect = false
                    items.append(v)
                default: break
                }
            }
        }
        return items
    }

    private func item(_ engine: String, _ title: String, _ note: String, _ size: Int64, _ risk: Risk, _ preset: Preset?,
                      _ cmd: [String]) -> CleanupItem {
        let c = ShellCommand(tool: engine, args: Array(cmd.dropFirst()))
        return CleanupItem(id: "\(engine):\(cmd.joined(separator: " "))", category: .containers, title: title, note: note,
                           location: c.display, size: size, risk: risk, preset: preset, action: .commands([c]))
    }

    private func stoppedDocker(_ ctx: ScanContext) async -> CleanupItem? {
        let raw = FS.home + "/Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw"
        guard FS.exists(raw) else { return nil }
        let size = await FS.size(raw)
        guard size > 1_000_000_000 else { return nil }
        var i = CleanupItem(id: "docker:stopped", category: .containers, title: "Docker disk image",
                            note: "Start Docker so Sweep can see what can be pruned", location: FS.pretty(raw), size: size,
                            risk: .review, action: .commands([]), autoSelect: false)
        i.blockedReason = "Docker not running"
        return i
    }

    private func parseRows(_ out: String) -> [[String: Any]] {
        let trimmed = out.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("["), let arr = try? JSONSerialization.jsonObject(with: Data(trimmed.utf8)) as? [[String: Any]] { return arr }
        return trimmed.split(separator: "\n").compactMap {
            try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any]
        }
    }

    /// "12.35GB (93%)" → bytes (decimal units, as Docker prints them).
    func parseSize(_ s: String) -> Int64 {
        let token = s.split(separator: " ").first.map(String.init) ?? ""
        guard let r = token.range(of: #"^[0-9.]+"#, options: .regularExpression), let n = Double(token[r]) else { return 0 }
        let unit = token[r.upperBound...].uppercased()
        let mult: Double = switch unit {
        case "KB": 1e3
        case "MB": 1e6
        case "GB": 1e9
        case "TB": 1e12
        default: 1
        }
        return Int64(n * mult)
    }
}

/// Self-hosted GitHub Actions runners keep every old version after an update.
struct RunnerRule: ScanRule {
    let category = CategoryID.ci

    func scan(_ ctx: ScanContext) async -> [CleanupItem] {
        var runners = FS.children(FS.home).filter { ($0 as NSString).lastPathComponent.hasPrefix("actions-runner") }
        for d in await ctx.projects.dirs() where d.names.contains(".runner") { runners.append(d.path) }
        var items: [CleanupItem] = []
        let busy = await Apps.processRunning("Runner.Worker")
        for r in Set(runners) where FS.exists(r + "/.runner") || FS.exists(r + "/config.sh") {
            let name = (r as NSString).lastPathComponent
            let live = ["bin", "externals"].compactMap { try? FS.fm.destinationOfSymbolicLink(atPath: r + "/" + $0) }
                .map { ($0 as NSString).lastPathComponent }
            let old = FS.children(r).filter { p in
                let n = (p as NSString).lastPathComponent
                return (n.hasPrefix("bin.") || n.hasPrefix("externals.")) && !live.contains(n)
            } + [r + "/_work/_update"].filter(FS.exists)
            if !old.isEmpty {
                old.forEach(ctx.report)
                let size = await FS.sizes(old).values.reduce(0, +)
                if size > 10_000_000 {
                    var i = CleanupItem(id: "runner-old:\(r)", category: .ci, title: "\(name) · old runner versions",
                                        note: "Versions the runner no longer points to", location: FS.pretty(r), size: size,
                                        risk: .safe, lastUsed: old.compactMap(FS.modified).max(), preset: .runnerLeftovers,
                                        action: .paths(old))
                    if busy { i.blockedReason = "A job is running" }
                    items.append(i)
                }
            }
            if var tools = await pathItem(r + "/_work/_tool", category: .ci, title: "\(name) · tool cache",
                                          note: "SDKs downloaded by workflows. The next run downloads them again.",
                                          risk: .review, ctx: ctx) {
                if busy { tools.blockedReason = "A job is running" }
                items.append(tools)
            }
        }
        return items
    }
}

/// Disk images and installers left in the usual download places.
struct InstallersRule: ScanRule {
    let category = CategoryID.installers
    static let exts: Set<String> = ["dmg", "pkg", "iso", "xip", "ipsw", "img"]

    func scan(_ ctx: ScanContext) async -> [CleanupItem] {
        let places = ["~/Downloads", "~/Desktop", "~/Library/Parallels/Downloads", "~/Library/iTunes/iPhone Software Updates",
                      "~/Library/Containers/com.utmapp.UTM/Data/Documents"].map(FS.expand)
        var items: [CleanupItem] = []
        for place in places {
            for f in FS.children(place) where Self.exts.contains((f as NSString).pathExtension.lowercased()) {
                ctx.report(f)
                let size = (try? FS.fm.attributesOfItem(atPath: f)[.size] as? Int64) ?? 0
                guard size >= 50_000_000 else { continue }
                items.append(CleanupItem(id: "inst:\(f)", category: .installers, title: (f as NSString).lastPathComponent,
                                         note: "Installer or disk image in \(FS.pretty(place))", location: FS.pretty(f),
                                         size: size, risk: .review, lastUsed: FS.modified(f), action: .paths([f])))
            }
        }
        return items
    }
}

/// Local LLMs: one item per Ollama model.
struct OllamaRule: ScanRule {
    let category = CategoryID.aiTools

    func scan(_ ctx: ScanContext) async -> [CleanupItem] {
        guard Shell.which("ollama") != nil else { return [] }
        ctx.report("ollama list")
        let r = await Shell.run("ollama", ["list"], timeout: 10)
        guard r.ok else { return [] }
        let parser = ContainersRule()
        return r.out.split(separator: "\n").dropFirst().compactMap { line in
            let cols = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            guard cols.count >= 4 else { return nil }
            let size = parser.parseSize(cols[2] + cols[3])
            guard size > 0 else { return nil }
            return CleanupItem(id: "ollama:\(cols[0])", category: .aiTools, title: "Ollama · \(cols[0])",
                               note: "Pulled again with ollama pull", location: "ollama rm \(cols[0])", size: size,
                               risk: .review, action: .commands([ShellCommand(tool: "ollama", args: ["rm", cols[0]])]),
                               autoSelect: false)
        }
    }
}
