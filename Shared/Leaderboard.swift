import Foundation

/// Week keys and weekly XP for the leaderboard. Pure, so it's unit tested.
enum LeaderboardMath {
    /// Weeks run Monday to Sunday (ISO 8601), in the person's own time zone.
    static func isoCalendar(timeZone: TimeZone = .current) -> Calendar {
        var c = Calendar(identifier: .iso8601)
        c.timeZone = timeZone
        return c
    }

    /// "2026-W51". Everyone in the same ISO week shares a key, so the weekly board compares the same week.
    static func weekKey(for day: Date, calendar: Calendar = isoCalendar()) -> String {
        let c = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: day)
        return String(format: "%04d-W%02d", c.yearForWeekOfYear ?? 0, c.weekOfYear ?? 0)
    }

    /// XP earned on days in the same week as `today`, up to and including today.
    /// Achievement XP isn't tied to a day, so it only counts toward all-time XP.
    static func weekXP(dayXP: [Date: Int], today: Date, calendar: Calendar = isoCalendar()) -> Int {
        let key = weekKey(for: today, calendar: calendar)
        return dayXP.filter { $0.key <= today && weekKey(for: $0.key, calendar: calendar) == key }
            .values.reduce(0, +)
    }
}
