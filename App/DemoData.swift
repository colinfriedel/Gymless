#if DEBUG
import SwiftData
import UIKit

/// Made-up data for App Store screenshots. Debug builds only, and only when launched with `-demo`.
/// It replaces everything stored in the Simulator, so never point it at real data.
enum DemoData {
    static var isOn: Bool { ProcessInfo.processInfo.arguments.contains("-demo") }

    private struct RNG {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func int(_ range: ClosedRange<Int>) -> Int {
            range.lowerBound + Int(next() % UInt64(range.count))
        }
    }

    /// Wipes the store and fills it with about two months of history.
    @MainActor
    static func seed(_ container: ModelContainer) {
        let context = container.mainContext
        try? context.delete(model: LogEntry.self)
        try? context.delete(model: TrainingDay.self)
        try? context.delete(model: Exercise.self)
        try? context.delete(model: GoalChange.self)
        try? context.delete(model: ActivityLog.self)
        try? context.delete(model: PlayerProgress.self)
        try? context.delete(model: Preferences.self)

        let engine = GoalEngine()
        let today = engine.logicalDay(for: .now, dayEndsHour: 3)

        let pull = Exercise(name: "Pullups", target: 100, order: 0, colorIndex: 0, symbol: "figure.climbing")
        let push = Exercise(name: "Pushups", target: 200, order: 1, colorIndex: 1, symbol: "figure.strengthtraining.functional")
        let squat = Exercise(name: "Squats", target: 150, order: 2, colorIndex: 2, symbol: "figure.strengthtraining.traditional")
        let list = [pull, push, squat]
        list.forEach(context.insert)

        let p = Preferences(today: today)
        p.onboarded = true
        p.rampEnabled = false
        p.paceEnabled = false   // pace depends on the real clock, which won't match the 9:41 status bar
        p.programStartDate = engine.addDays(-70, to: today)
        p.nextTrainingDate = today
        context.insert(p)

        // Two raises: about seven weeks ago and three weeks ago.
        let firstRaise = engine.addDays(-50, to: today), secondRaise = engine.addDays(-21, to: today)
        let start = [pull.key: 60, push.key: 120, squat.key: 100]
        let middle = [pull.key: 80, push.key: 160, squat.key: 120]
        let full = Dictionary(uniqueKeysWithValues: list.map { ($0.key, $0.target) })
        for ex in list {
            context.insert(GoalChange(exerciseID: ex.key, day: firstRaise, oldTarget: start[ex.key]!, newTarget: middle[ex.key]!,
                                      automatic: false))
            context.insert(GoalChange(exerciseID: ex.key, day: secondRaise, oldTarget: middle[ex.key]!, newTarget: ex.target,
                                      automatic: false))
        }

        var rng = RNG(state: 7)
        let setSize = [pull.key: 9...14, push.key: 20...32, squat.key: 25...35]
        for back in stride(from: 104, through: 1, by: -1) {
            // Rest days and a few short days early on; the last 61 days are a straight run.
            if back > 61 && (back % 5 == 0 || back % 7 == 3) {
                if back % 2 == 0 { context.insert(ActivityLog(day: engine.addDays(-back, to: today), kind: .run, amount: 3)) }
                continue
            }
            let short = back > 61 && back % 9 == 4
            let date = engine.addDays(-back, to: today)
            let targets = date < firstRaise ? start : date < secondRaise ? middle : full
            context.insert(TrainingDay(date: date, kind: .training, targets: targets, rampPercent: 100))
            var minute = 6 * 60 + 30 + rng.int(0...60)
            for ex in list {
                var left = targets[ex.key]!
                if short { left = left * rng.int(40...85) / 100 }
                // Some days go past the target.
                else if rng.int(0...9) < 4 { left += rng.int(1...4) * 5 }
                // Pullups are usually done by late morning (that's what triggers the "Getting easy?" card).
                if ex === push { minute = max(minute, 12 * 60 + rng.int(0...120)) }
                if ex === squat { minute = max(minute, 17 * 60 + rng.int(0...90)) }
                while left > 0 {
                    let reps = min(left, rng.int(setSize[ex.key]!))
                    left -= reps
                    let at = date.addingTimeInterval(Double(minute) * 60)
                    context.insert(LogEntry(day: date, exerciseID: ex.key, movement: ex.name, reps: reps, loggedAt: at, kind: .add))
                    minute += rng.int(12...30)
                }
            }
        }

        // Today, as seen at 9:41 AM: pullups done before breakfast, pushups underway, squats later.
        let todaySets: [(Exercise, [Int])] = [(pull, [14, 12, 12, 11, 10, 11, 10, 10, 10]),
                                              (push, [30, 28, 25, 25, 22])]
        var at = engine.startOfDay(today).addingTimeInterval(6 * 3600 + 35 * 60)
        for (ex, sets) in todaySets {
            for reps in sets {
                context.insert(LogEntry(day: today, exerciseID: ex.key, movement: ex.name, reps: reps, loggedAt: at, kind: .add))
                at.addTimeInterval(9 * 60)
            }
        }
        try? context.save()
        UserDefaults.standard.removeObject(forKey: "suggestionSnoozes")
    }

    // MARK: Friends

    static let myID = "demo-me"

    /// Writes a friends list into the defaults `Friends` reads at launch.
    static func writeFriendDefaults() {
        let d = UserDefaults.standard
        d.set("Casey", forKey: "friends.name")
        d.set(true, forKey: "friends.sharing")
        d.set(myID, forKey: "friends.myProfileID")
        d.set("Pushup Prodigy", forKey: "friends.title")
        d.set(friends.map(\.id), forKey: "friends.ids")
        d.set([String: String](), forKey: "friends.friendPhotoIDs")
        d.set([String: String](), forKey: "friends.blocked")
        d.set("casey", forKey: "friends.username")
        d.removeObject(forKey: "friends.outgoing")
        d.removeObject(forKey: "friends.declined")
        d.set(true, forKey: "friends.onLeaderboard")
        if let data = try? JSONEncoder().encode(friends) { d.set(data, forKey: "friends.cache") }
        if let jpeg = ProfilePhotos.squareJPEG(avatar()), ProfilePhotos.write(jpeg, to: ProfilePhotos.myURL) {
            d.set("demo-photo", forKey: "friends.photoID")
            d.set("demo-photo", forKey: "friends.uploadedPhotoID")
        }
    }

    /// Kudos already given and received, for the friends list.
    static let kudosByFriend: [String: Set<String>] = ["demo-maya": [myID, "demo-jordan", "demo-priya"],
                                                       "demo-dev": ["demo-maya"]]
    static let kudosReceived: Set<String> = []

    /// A made-up leaderboard, with you placed by your real score.
    static func boardEntries(_ kind: BoardKind, me: LeaderboardEntry?) -> [LeaderboardEntry] {
        let week = LeaderboardMath.weekKey(for: .now)
        let people: [(String, String, String, Int, Int, Int, Int)] = [
            ("demo-b1", "Jamie", "jamieliftz", 48, 120, 61_200, 5_480),
            ("demo-b2", "Ana Souza", "anasouza", 44, 96, 52_900, 5_110),
            ("demo-maya", "Maya", "maya", 21, 63, 16_400, 4_870),
            ("demo-b3", "Theo", "theo.trains", 39, 41, 44_100, 4_620),
            ("demo-b4", "Kenji", "kenji_k", 35, 58, 38_700, 4_390),
            ("demo-b5", "Lucía", "luciafit", 30, 22, 30_200, 4_120),
            ("demo-b6", "Noah", "noahdoespullups", 27, 34, 25_800, 3_760),
            ("demo-jordan", "Jordan", "jordan", 12, 27, 9_900, 3_510),
            ("demo-b7", "Grace", "gracereps", 24, 17, 21_300, 3_240),
            ("demo-b8", "Omar", "omar.moves", 19, 12, 14_800, 2_980),
            ("demo-priya", "Priya", "priya", 9, 15, 6_300, 2_610),
            ("demo-b9", "Sky", "skyhigh", 15, 9, 11_200, 2_150),
        ]
        var entries = people.map { LeaderboardEntry(id: $0.0, name: $0.1, username: $0.2, level: $0.3, streak: $0.4,
                                               totalXP: $0.5, weekXP: $0.6, weekKey: week) }
        if let me { entries.append(me) }
        return entries.sorted { kind == .week ? $0.weekXP > $1.weekXP : $0.totalXP > $1.totalXP }
    }

    static let incomingRequests = [PersonCard(id: "demo-riley", name: "Riley", username: "riley.runs")]

    /// Made-up search results: a friend, a stranger, and Riley (who already asked).
    static func searchResults(_ text: String) -> [PersonCard] {
        let people = [PersonCard(id: "demo-alex", name: "Alex Kim", username: "alexk"),
                      PersonCard(id: "demo-alexis", name: "Alexis", username: "lexi_lifts"),
                      PersonCard(id: "demo-maya", name: "Maya", username: "maya"),
                      PersonCard(id: "demo-riley", name: "Riley", username: "riley.runs")]
        let key = NameRules.searchKey(NameRules.normalizeUsername(text))
        return people.filter { NameRules.searchKey($0.name).hasPrefix(key) || ($0.username ?? "").hasPrefix(key) }
    }

    private static func line(_ name: String, _ symbol: String, _ color: Int, _ total: Int, _ target: Int) -> FriendProfile.ExerciseLine {
        FriendProfile.ExerciseLine(name: name, symbol: symbol, colorIndex: color, total: total, target: target)
    }

    private static func badges(_ ids: [String]) -> [FriendProfile.Badge] {
        let all = Dictionary(GoalEngine.fixedMilestones.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return ids.compactMap { all[$0].map { FriendProfile.Badge(id: $0.id, title: $0.title, symbol: $0.symbol) } }
    }

    static var friends: [FriendProfile] {
        let engine = GoalEngine()
        let day = engine.logicalDay(for: .now, dayEndsHour: 3)
        let key = FriendProfile.dayKey(for: day)
        func profile(_ id: String, _ name: String, streak: Int, best: Int, level: Int, xp: Int, cleared days: Int,
                     done: Bool, at minutes: Int = 0, exercises: [FriendProfile.ExerciseLine], badges ids: [String]) -> FriendProfile {
            let goal = exercises.reduce(0) { $0 + $1.target }
            let reps = exercises.reduce(0) { $0 + min($1.total, $1.target) }
            return FriendProfile(id: id, name: name, streak: streak, longestStreak: best, level: level, totalXP: xp,
                                 daysCleared: days, dayKey: key, isTrainingDay: true,
                                 completion: goal == 0 ? 0 : Double(reps) / Double(goal), cleared: done,
                                 clearedAt: done ? engine.startOfDay(day).addingTimeInterval(Double(minutes) * 60) : nil,
                                 exercises: exercises, achievements: badges(ids), achievementTotal: 40, updatedAt: .now,
                                 title: GoalEngine.displayTitle(chosen: nil, level: level), photoID: nil,
                                 // Dev stands in for a friend on an older version, which doesn't share records.
                                 records: id == "demo-dev" ? nil : exercises.map {
                                     FriendProfile.RecordLine(name: $0.name, symbol: $0.symbol, colorIndex: $0.colorIndex,
                                                              lifetime: $0.target * days, bestSet: $0.target / 4)
                                 })
        }
        return [
            profile("demo-maya", "Maya", streak: 63, best: 63, level: 21, xp: 0, cleared: 71, done: true, at: 7 * 60 + 12,
                    exercises: [line("Pullups", "figure.climbing", 0, 60, 60),
                                line("Pushups", "figure.strengthtraining.functional", 1, 150, 150),
                                line("Situps", "figure.core.training", 3, 100, 100)],
                    badges: ["clear1", "clear10", "clear25", "clear50", "streak5", "streak10", "streak25", "beforeNine", "raise1"]),
            profile("demo-jordan", "Jordan", streak: 27, best: 31, level: 12, xp: 0, cleared: 40, done: false,
                    exercises: [line("Pushups", "figure.strengthtraining.functional", 1, 140, 200),
                                line("Squats", "figure.strengthtraining.traditional", 2, 100, 100)],
                    badges: ["clear1", "clear10", "clear25", "streak5", "streak25", "earlyBird"]),
            profile("demo-priya", "Priya", streak: 15, best: 22, level: 9, xp: 0, cleared: 30, done: false,
                    exercises: [line("Pullups", "figure.climbing", 0, 25, 50),
                                line("Dips", "figure.strengthtraining.functional", 4, 30, 50),
                                line("Lunges", "figure.step.training", 5, 40, 100)],
                    badges: ["clear1", "clear10", "clear25", "streak5", "streak10"]),
            profile("demo-dev", "Dev", streak: 8, best: 19, level: 6, xp: 0, cleared: 21, done: true, at: 6 * 60 + 48,
                    exercises: [line("Burpees", "figure.mixed.cardio", 4, 50, 50),
                                line("Pushups", "figure.strengthtraining.functional", 1, 100, 100)],
                    badges: ["clear1", "clear10", "streak5", "buzzer"]),
            profile("demo-sam", "Sam", streak: 3, best: 12, level: 4, xp: 0, cleared: 14, done: false,
                    exercises: [line("Squats", "figure.strengthtraining.traditional", 2, 0, 100),
                                line("Situps", "figure.core.training", 3, 20, 100)],
                    badges: ["clear1", "clear10", "streak5"]),
        ]
    }

    /// A simple illustrated avatar (no real person).
    private static func avatar() -> UIImage {
        let size = CGSize(width: 320, height: 320)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            let colors = [UIColor(red: 0.20, green: 0.78, blue: 0.45, alpha: 1).cgColor,
                          UIColor(red: 0.05, green: 0.35, blue: 0.55, alpha: 1).cgColor]
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 1])!
            ctx.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 320, y: 320), options: [])
            let config = UIImage.SymbolConfiguration(pointSize: 170, weight: .semibold)
            if let symbol = UIImage(systemName: "figure.strengthtraining.traditional", withConfiguration: config)?
                .withTintColor(.white, renderingMode: .alwaysOriginal) {
                let s = symbol.size
                symbol.draw(in: CGRect(x: (320 - s.width) / 2, y: (320 - s.height) / 2, width: s.width, height: s.height))
            }
        }
    }
}
#endif
