import Foundation

/// The tiles on History, in their default order. The raw values are stored, so don't rename them.
enum HistoryTile: String, CaseIterable, Identifiable {
    case training, rest, records, totals, achievements

    var id: String { rawValue }

    var title: String {
        switch self {
        case .training: "Training days"
        case .rest: "Rest days"
        case .records: "Records"
        case .totals: "Daily totals"
        case .achievements: "Achievements"
        }
    }

    /// Reads a saved order. Unknown and repeated names are dropped; tiles missing from it go at the end.
    static func order(from saved: String) -> [HistoryTile] {
        var out: [HistoryTile] = []
        for name in saved.split(separator: ",") {
            if let tile = HistoryTile(rawValue: String(name)), !out.contains(tile) { out.append(tile) }
        }
        return out + allCases.filter { !out.contains($0) }
    }

    static func save(_ order: [HistoryTile]) -> String { order.map(\.rawValue).joined(separator: ",") }
}

extension GoalEngine {
    static let historyWeeks = 16

    /// Splits the last 16 weeks into training days and rest days, both oldest first.
    /// Rest days are every other day since the first training day or activity (`active`), up to today.
    func historyDays(training: Set<Date>, active: Set<Date>, today: Date) -> (training: [Date], rest: [Date]) {
        let today = startOfDay(today)
        let training = Set(training.map(startOfDay)), active = Set(active.map(startOfDay))
        let first = training.union(active).union([today]).min()!
        let window = (0..<Self.historyWeeks * 7).reversed().map { addDays(-$0, to: today) }
        return (window.filter { training.contains($0) },
                window.filter { !training.contains($0) && $0 >= first })
    }
}
