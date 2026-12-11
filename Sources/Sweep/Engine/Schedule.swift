import Foundation

/// When the weekly Quick Clean runs: a weekday and a time of day.
struct WeeklySchedule: Equatable {
    /// Calendar weekday: 1 is Sunday, 7 is Saturday.
    var weekday: Int
    /// Minutes after midnight.
    var minutes: Int

    /// The order the day picker shows them in, Monday first.
    static let weekdays = [2, 3, 4, 5, 6, 7, 1]
    static let times = [8, 9, 10, 12, 14, 18, 22].map { $0 * 60 }

    static func dayName(_ weekday: Int) -> String {
        let names = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
        return names[(max(1, min(7, weekday))) - 1]
    }

    static func timeLabel(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    private var components: DateComponents {
        var c = DateComponents()
        c.weekday = weekday
        c.hour = minutes / 60
        c.minute = minutes % 60
        c.second = 0
        return c
    }

    /// The first time it runs after `date`.
    func next(after date: Date, calendar: Calendar = .current) -> Date {
        calendar.nextDate(after: date, matching: components, matchingPolicy: .nextTime)
            ?? date.addingTimeInterval(7 * 86400)
    }

    /// The last time it was due, at or before `date`.
    func previous(atOrBefore date: Date, calendar: Calendar = .current) -> Date {
        calendar.nextDate(after: date.addingTimeInterval(1), matching: components, matchingPolicy: .nextTime,
                          direction: .backward)
            ?? date.addingTimeInterval(-7 * 86400)
    }
}

extension Fmt {
    /// "Sun 13 Dec, 10:00", in English like the rest of the UI.
    static func slot(_ d: Date) -> String { slotFormatter.string(from: d) }
    private static let slotFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE d MMM, HH:mm"
        return f
    }()

    /// "in 20 min", "in 5 h", "tomorrow", "in 2 days".
    static func until(_ d: Date, now: Date = Date()) -> String {
        let s = d.timeIntervalSince(now)
        if s < 60 { return "now" }
        if s < 3600 { return "in \(Int(s / 60)) min" }
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: d)).day ?? 0
        if days == 0 { return "in \(Int((s / 3600).rounded())) h" }
        return days == 1 ? "tomorrow" : "in \(days) days"
    }
}
