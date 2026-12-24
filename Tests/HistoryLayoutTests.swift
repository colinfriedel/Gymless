import XCTest

final class HistoryLayoutTests: XCTestCase {
    private var engine: GoalEngine!

    override func setUp() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        engine = GoalEngine(calendar: cal)
    }

    private func d(_ month: Int, _ day: Int) -> Date {
        engine.calendar.date(from: DateComponents(year: 2026, month: month, day: day))!
    }

    func testEveryOtherDaySplitsWithNoGaps() {
        let training: Set = [d(12, 1), d(12, 3), d(12, 5), d(12, 7)]
        let split = engine.historyDays(training: training, active: [d(12, 2)], today: d(12, 7))
        XCTAssertEqual(split.training, [d(12, 1), d(12, 3), d(12, 5), d(12, 7)])
        XCTAssertEqual(split.rest, [d(12, 2), d(12, 4), d(12, 6)])
    }

    func testRestDaysStartAtTheFirstActivityOrTrainingDay() {
        let split = engine.historyDays(training: [d(12, 5)], active: [d(12, 3)], today: d(12, 6))
        XCTAssertEqual(split.rest, [d(12, 3), d(12, 4), d(12, 6)])
        // Nothing logged yet: only today.
        let empty = engine.historyDays(training: [], active: [], today: d(12, 6))
        XCTAssertEqual(empty.training, [])
        XCTAssertEqual(empty.rest, [d(12, 6)])
    }

    func testOnlyTheLast16WeeksAcrossDaylightSaving() {
        // The window crosses the November 1 clock change.
        let today = d(12, 7)
        let all = Set((0..<200).map { engine.addDays(-$0, to: today) })
        let split = engine.historyDays(training: all, active: [], today: today)
        XCTAssertEqual(split.training.count, 112)
        XCTAssertEqual(split.training.last, today)
        XCTAssertEqual(split.rest, [])
    }

    func testTileOrder() {
        XCTAssertEqual(HistoryTile.order(from: ""), [.training, .rest, .records, .totals, .achievements])
        XCTAssertEqual(HistoryTile.order(from: "totals,training"), [.totals, .training, .rest, .records, .achievements])
        XCTAssertEqual(HistoryTile.order(from: "rest,gone,rest"), [.rest, .training, .records, .totals, .achievements])
        let custom: [HistoryTile] = [.achievements, .records, .rest, .training, .totals]
        XCTAssertEqual(HistoryTile.order(from: HistoryTile.save(custom)), custom)
    }
}
