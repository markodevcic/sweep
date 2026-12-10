import Foundation
import ServiceManagement
import UserNotifications

enum HistoryStore {
    static var url: URL {
        let dir = URL(fileURLWithPath: FS.home + "/Library/Application Support/Sweep", isDirectory: true)
        try? FS.fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("history.json")
    }

    static func load() -> [HistoryEntry] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return (try? d.decode([HistoryEntry].self, from: data)) ?? []
    }

    static func save(_ entries: [HistoryEntry]) {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted]
        try? e.encode(entries).write(to: url, options: .atomic)
    }
}

/// User settings, stored in UserDefaults.
enum Prefs {
    static let d = UserDefaults.standard

    static var onboarded: Bool {
        get { d.bool(forKey: "onboarded") }
        set { d.set(newValue, forKey: "onboarded") }
    }

    static var projectRoots: [String] {
        get { d.stringArray(forKey: "projectRoots") ?? defaultRoots() }
        set { d.set(newValue, forKey: "projectRoots") }
    }

    static var excluded: [String] {
        get { d.stringArray(forKey: "excluded") ?? ["~/Documents", "~/.ssh", "~/.gnupg", "~/.password-store"] }
        set { d.set(newValue, forKey: "excluded") }
    }

    static var inactiveDays: Int {
        get { d.object(forKey: "inactiveDays") as? Int ?? 30 }
        set { d.set(newValue, forKey: "inactiveDays") }
    }

    static var lowDiskGB: Int {
        get { d.object(forKey: "lowDiskGB") as? Int ?? 20 }
        set { d.set(newValue, forKey: "lowDiskGB") }
    }

    static var deleteMode: DeleteMode {
        get { DeleteMode(rawValue: d.string(forKey: "deleteMode") ?? "") ?? .trash }
        set { d.set(newValue.rawValue, forKey: "deleteMode") }
    }

    static var quickPresets: Set<Preset> {
        get {
            guard let raw = d.stringArray(forKey: "quickPresets") else { return Preset.defaultQuick }
            return Set(raw.compactMap(Preset.init(rawValue:)))
        }
        set { d.set(newValue.map(\.rawValue), forKey: "quickPresets") }
    }

    static var menuBarIcon: Bool {
        get { d.object(forKey: "menuBarIcon") as? Bool ?? true }
        set { d.set(newValue, forKey: "menuBarIcon") }
    }

    static var weeklyScan: Bool {
        get { d.bool(forKey: "weeklyScan") }
        set { d.set(newValue, forKey: "weeklyScan") }
    }

    static var quitAppsWithoutAsking: Bool {
        get { d.bool(forKey: "quitAppsWithoutAsking") }
        set { d.set(newValue, forKey: "quitAppsWithoutAsking") }
    }

    static var updateAutoCheck: Bool {
        get { d.object(forKey: "updateAutoCheck") as? Bool ?? true }
        set { d.set(newValue, forKey: "updateAutoCheck") }
    }

    static var updateLastChecked: Date? {
        get { d.object(forKey: "updateLastChecked") as? Date }
        set { d.set(newValue, forKey: "updateLastChecked") }
    }

    /// A version the user chose to skip: no sidebar or menu bar notice for it.
    static var updateSkipped: String? {
        get { d.string(forKey: "updateSkipped") }
        set { d.set(newValue, forKey: "updateSkipped") }
    }

    /// The last version an automatic check announced, so the update window opens once per version.
    static var updateAnnounced: String? {
        get { d.string(forKey: "updateAnnounced") }
        set { d.set(newValue, forKey: "updateAnnounced") }
    }

    static var lastScan: Date? {
        get { d.object(forKey: "lastScan") as? Date }
        set { d.set(newValue, forKey: "lastScan") }
    }

    static var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            if newValue { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
        }
    }

    /// Folders that usually hold code.
    static func defaultRoots() -> [String] {
        let guesses = ["~/Projects", "~/Developer", "~/Development", "~/dev", "~/code", "~/Code", "~/src", "~/repos",
                       "~/workspace", "~/Work", "~/git", "~/GitHub", "~/StudioProjects", "~/AndroidStudioProjects", "~/actions-runner/_work"]
        let found = guesses.filter { FS.isDir(FS.expand($0)) }
        return found.isEmpty ? ["~/Documents"] : found
    }

    static func scanSettings() -> ScanSettings {
        ScanSettings(projectRoots: projectRoots, excluded: excluded, inactiveDays: inactiveDays)
    }
}

enum Notifier {
    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func post(_ title: String, _ body: String) {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }
}
