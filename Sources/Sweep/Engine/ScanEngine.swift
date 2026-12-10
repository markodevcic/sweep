import Foundation

enum ScanEngine {
    /// Every rule, grouped by the category it reports into.
    static func rules() -> [ScanRule] {
        var rules: [ScanRule] = [
            XcodeRule(), SimulatorRule(), ProjectArtifactsRule(), WorktreeRule(), AppCachesRule(),
            SDKRule(), EditorExtensionsRule(), ContainersRule(), RunnerRule(), InstallersRule(), OllamaRule()
        ]
        let defs = Dictionary(grouping: Catalog.all(), by: \.category)
        for (cat, list) in defs { rules.append(CatalogRule(category: cat, defs: list)) }
        return rules
    }

    /// Categories shown in the scan list, in display order.
    static let displayOrder: [CategoryID] = [
        .xcode, .simulators, .projects, .worktrees, .appCaches, .devTools, .sdks, .containers, .ides,
        .aiTools, .ci, .installers, .trashLogs, .unknown
    ]

    /// Runs the rules in parallel. Callbacks arrive on the main actor.
    static func run(settings: ScanSettings, onlyPresets: Set<Preset>? = nil,
                    onPath: @escaping @MainActor (String) -> Void,
                    onCategoryStart: @escaping @MainActor (CategoryID) -> Void,
                    onItems: @escaping @MainActor (CategoryID, [CleanupItem], Bool) -> Void) async -> [CleanupItem] {
        let ctx = ScanContext(settings: settings) { p in Task { @MainActor in onPath(p) } }
        var rules = rules()
        if let onlyPresets { rules = rules.filter { relevant($0, onlyPresets) } }

        // How many rules feed each category, so we know when a category is finished.
        var remaining = Dictionary(grouping: rules, by: \.category).mapValues(\.count)
        for cat in remaining.keys { await onCategoryStart(cat) }
        if onlyPresets == nil { remaining[.unknown] = 1; await onCategoryStart(.unknown) }

        var all: [CleanupItem] = []
        await withTaskGroup(of: (CategoryID, [CleanupItem]).self) { group in
            for rule in rules {
                group.addTask { (rule.category, await rule.scan(ctx)) }
            }
            for await (cat, found) in group {
                let kept = filter(found, settings: settings, onlyPresets: onlyPresets)
                all += kept
                // Items can belong to a different category than the rule that found them.
                for (c, list) in Dictionary(grouping: kept, by: \.category) where c != cat {
                    await onItems(c, list, false)
                }
                remaining[cat, default: 1] -= 1
                await onItems(cat, kept.filter { $0.category == cat }, remaining[cat] == 0)
            }
        }
        if onlyPresets == nil {
            let unknown = filter(await UnknownLargeRule.scan(ctx, claimedBy: all), settings: settings, onlyPresets: nil)
            all += unknown
            await onItems(.unknown, unknown, true)
        }
        return all
    }

    private static func relevant(_ rule: ScanRule, _ presets: Set<Preset>) -> Bool {
        switch rule.category {
        case .xcode: return presets.contains(.derivedData)
        case .simulators: return presets.contains(.deadSimulators)
        case .projects: return presets.contains(.buildFolders)
        case .appCaches, .ides: return presets.contains(.appCaches)
        case .devTools: return presets.contains(.toolCaches)
        case .containers: return presets.contains(.containerCache)
        case .ci: return presets.contains(.runnerLeftovers)
        case .trashLogs: return presets.contains(.logsTrash)
        default: return false
        }
    }

    private static func filter(_ items: [CleanupItem], settings: ScanSettings, onlyPresets: Set<Preset>?) -> [CleanupItem] {
        let excluded = settings.excluded.map(FS.expand)
        return items.filter { item in
            if let only = onlyPresets {
                guard let p = item.preset, only.contains(p), item.risk == .safe, !item.isBlocked else { return false }
            }
            let paths: [String]
            switch item.action {
            case .paths(let p), .contents(let p): paths = p
            case .commands: paths = [FS.expand(item.location)]
            }
            return !paths.contains { p in excluded.contains { p == $0 || p.hasPrefix($0 + "/") } }
        }
    }
}
