import Foundation

struct XcodeRule: ScanRule {
    let category = CategoryID.xcode

    func scan(_ ctx: ScanContext) async -> [CleanupItem] {
        var items: [CleanupItem] = []
        let dev = FS.home + "/Library/Developer/Xcode"
        let xcodeRunning = Apps.isRunning(bundleID: "com.apple.dt.Xcode")
        if var dd = await pathItem(dev + "/DerivedData", category: .xcode, title: "DerivedData",
                                   note: "Build cache of every Xcode project. The next build is slower.",
                                   risk: .safe, preset: .derivedData, keepFolder: true, ctx: ctx) {
            if xcodeRunning { dd.warning = "Xcode is open" }
            items.append(dd)
        }
        for platform in ["iOS", "watchOS", "tvOS", "xrOS", "visionOS", "macOS"] {
            for v in FS.children(dev + "/\(platform) DeviceSupport") where FS.isDir(v) {
                let name = (v as NSString).lastPathComponent
                if let item = await pathItem(v, category: .xcode, title: "\(platform) DeviceSupport · \(name)",
                                             note: "Symbols for a device. Copied again when you plug it in (a few minutes).",
                                             risk: .review, ctx: ctx) {
                    items.append(item)
                }
            }
        }
        return items
    }
}

struct SimulatorRule: ScanRule {
    let category = CategoryID.simulators

    private struct List: Decodable {
        struct Device: Decodable {
            let udid: String
            let name: String
            let state: String
            let isAvailable: Bool?
            let dataPath: String?
            let availabilityError: String?
        }
        let devices: [String: [Device]]
    }

    func scan(_ ctx: ScanContext) async -> [CleanupItem] {
        guard FS.exists("/usr/bin/xcrun"), FS.isDir(FS.home + "/Library/Developer/CoreSimulator") else { return [] }
        let r = await Shell.run("/usr/bin/xcrun", ["simctl", "list", "devices", "-j"], timeout: 60)
        guard r.ok, let list = try? JSONDecoder().decode(List.self, from: Data(r.out.utf8)) else { return [] }
        var items: [CleanupItem] = []
        var booted = Set<String>()
        for (runtimeID, devices) in list.devices {
            let runtime = prettyRuntime(runtimeID)
            for d in devices {
                let dir = d.dataPath.map { ($0 as NSString).deletingLastPathComponent }
                    ?? FS.home + "/Library/Developer/CoreSimulator/Devices/\(d.udid)"
                ctx.report(dir)
                let size = await FS.size(dir)
                let title = "\(d.name) · \(runtime)"
                if d.state == "Booted" {
                    booted.insert(d.udid)
                    guard size > 200_000_000 else { continue }
                    var item = CleanupItem(id: "sim:\(d.udid)", category: .simulators, title: title,
                                           note: "Skipped while it is running", location: FS.pretty(dir), size: size,
                                           risk: .review, lastUsed: FS.modified(dir + "/data"),
                                           action: .commands([ShellCommand(tool: "/usr/bin/xcrun", args: ["simctl", "erase", d.udid])]))
                    item.blockedReason = "Running"
                    items.append(item)
                } else if d.isAvailable == false {
                    items.append(CleanupItem(id: "sim:\(d.udid)", category: .simulators, title: title,
                                             note: "Its runtime is gone, so it can never start again", location: FS.pretty(dir),
                                             size: size, risk: .safe, lastUsed: FS.modified(dir + "/data"), preset: .deadSimulators,
                                             action: .commands([ShellCommand(tool: "/usr/bin/xcrun", args: ["simctl", "delete", d.udid])])))
                } else if size > 300_000_000 {
                    items.append(CleanupItem(id: "sim:\(d.udid)", category: .simulators, title: "\(title) · erase",
                                             note: "The simulator stays, installed apps and data are erased", location: FS.pretty(dir),
                                             size: size, risk: .review, lastUsed: FS.modified(dir + "/data"),
                                             action: .commands([ShellCommand(tool: "/usr/bin/xcrun", args: ["simctl", "erase", d.udid])]),
                                             autoSelect: false))
                }
            }
        }
        // DeviceFS is an FSKit mount of CoreDeviceService's container: reading it can hang on a
        // privacy prompt, and Xcode manages it itself, so it is left alone.
        return items
    }

    private func prettyRuntime(_ id: String) -> String {
        // com.apple.CoreSimulator.SimRuntime.iOS-26-1 → iOS 26.1
        let last = id.split(separator: ".").last.map(String.init) ?? id
        var parts = last.split(separator: "-").map(String.init)
        guard parts.count >= 2 else { return last }
        let os = parts.removeFirst()
        let version = parts.prefix { Int($0) != nil }.joined(separator: ".")
        return version.isEmpty ? last : "\(os) \(version)"
    }
}
