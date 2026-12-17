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

    /// Items unticked under a Quick Clean preset, by `CleanupItem.skipKey`.
    static var skipped: Set<String> {
        get { Set(d.stringArray(forKey: "skippedItems") ?? []) }
        set { d.set(newValue.sorted(), forKey: "skippedItems") }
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

    /// The weekly Quick Clean. Off until the user turns it on.
    static var autoClean: Bool {
        get { d.bool(forKey: "autoClean") }
        set { d.set(newValue, forKey: "autoClean") }
    }

    /// Calendar weekday, 1 is Sunday.
    static var autoCleanWeekday: Int {
        get { (d.object(forKey: "autoCleanWeekday") as? Int).flatMap { (1...7).contains($0) ? $0 : nil } ?? 1 }
        set { d.set(newValue, forKey: "autoCleanWeekday") }
    }

    /// Minutes after midnight.
    static var autoCleanMinutes: Int {
        get { (d.object(forKey: "autoCleanMinutes") as? Int).flatMap { (0..<1440).contains($0) ? $0 : nil } ?? 600 }
        set { d.set(newValue, forKey: "autoCleanMinutes") }
    }

    /// When the schedule was turned on or changed. Times before it never count as missed.
    static var autoCleanSince: Date? {
        get { d.object(forKey: "autoCleanSince") as? Date }
        set { d.set(newValue, forKey: "autoCleanSince") }
    }

    /// When the weekly Quick Clean last started.
    static var autoCleanLast: Date? {
        get { d.object(forKey: "autoCleanLast") as? Date }
        set { d.set(newValue, forKey: "autoCleanLast") }
    }

    /// One upcoming run the user chose to skip.
    static var autoCleanSkip: Date? {
        get { d.object(forKey: "autoCleanSkip") as? Date }
        set { d.set(newValue, forKey: "autoCleanSkip") }
    }

    /// Set once the menu bar has explained that ⌘Q keeps Sweep running.
    static var quitHandoffSeen: Bool {
        get { d.bool(forKey: "quitHandoffSeen") }
        set { d.set(newValue, forKey: "quitHandoffSeen") }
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
    struct Action {
        var id: String
        var title: String
        /// Opens Sweep's window when picked.
        var opensApp = false
    }

    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// `kind` comes back to `NotificationRouter` when the notification or one of its actions is clicked.
    static func post(_ title: String, _ body: String, kind: String = "general", actions: [Action] = []) {
        let center = UNUserNotificationCenter.current()
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.userInfo = ["kind": kind]
        if !actions.isEmpty {
            // Action titles carry sizes, so the category is rebuilt for each notification.
            let id = "sweep." + kind
            let category = UNNotificationCategory(identifier: id, actions: actions.map {
                UNNotificationAction(identifier: $0.id, title: $0.title, options: $0.opensApp ? [.foreground] : [])
            }, intentIdentifiers: [])
            center.setNotificationCategories([category])
            c.categoryIdentifier = id
        }
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }
}

/// Sends clicks on Sweep's notifications to the app, and shows them while Sweep is in front.
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = NotificationRouter()
    /// Kind and action identifier; the action is `UNNotificationDefaultActionIdentifier` for a plain click.
    @MainActor var handle: (String, String) -> Void = { _, _ in }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let kind = response.notification.request.content.userInfo["kind"] as? String ?? ""
        let action = response.actionIdentifier
        Task { @MainActor in self.handle(kind, action) }
        completionHandler()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }
}
