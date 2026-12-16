import XCTest

final class LeaderboardTests: XCTestCase {
    private let utc = LeaderboardMath.isoCalendar(timeZone: TimeZone(identifier: "UTC")!)

    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
        utc.date(from: DateComponents(year: y, month: m, day: d))!
    }

    func testWeekKeys() {
        XCTAssertEqual(LeaderboardMath.weekKey(for: day(2026, 12, 14), calendar: utc), "2026-W51") // Monday
        XCTAssertEqual(LeaderboardMath.weekKey(for: day(2026, 12, 20), calendar: utc), "2026-W51") // Sunday
        XCTAssertEqual(LeaderboardMath.weekKey(for: day(2026, 12, 21), calendar: utc), "2026-W52")
        // Jan 1 2027 is a Friday, so it belongs to the last ISO week of 2026.
        XCTAssertEqual(LeaderboardMath.weekKey(for: day(2027, 1, 1), calendar: utc), "2026-W53")
        XCTAssertEqual(LeaderboardMath.weekKey(for: day(2027, 1, 4), calendar: utc), "2027-W01")
    }

    func testWeekXPCountsOnlyThisWeekUpToToday() {
        let xp: [Date: Int] = [
            day(2026, 12, 13): 500, // last Sunday
            day(2026, 12, 14): 300, // Monday
            day(2026, 12, 15): 200,
            day(2026, 12, 16): 100, // today
            day(2026, 12, 17): 999, // future (shouldn't exist, but ignored)
        ]
        XCTAssertEqual(LeaderboardMath.weekXP(dayXP: xp, today: day(2026, 12, 16), calendar: utc), 600)
        XCTAssertEqual(LeaderboardMath.weekXP(dayXP: [:], today: day(2026, 12, 16), calendar: utc), 0)
    }
}
