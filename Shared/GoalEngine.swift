import Foundation

// MARK: - Value types

/// Reps (or targets) per exercise, keyed by exercise id.
typealias Counts = [String: Int]

extension Dictionary where Key == String, Value == Int {
    var total: Int { values.reduce(0, +) }
}

enum DayKind: String, Codable { case training, rest }
enum DayStatus: String, Codable { case inProgress, cleared, partial, missed, rest }
enum EntryKind: String, Codable { case add, correction }

struct EntryRecord: Equatable {
    var day: Date
    var exercise: String
    var reps: Int
    var kind: EntryKind
    var loggedAt: Date
}

/// Optional rest-day activities. They earn extra XP and never count toward a goal or streak.
enum ActivityKind: String, CaseIterable, Codable, Identifiable {
    case run, hike, walk, bike, swim, meditate, read, journal

    enum Unit: Equatable { case miles, yards, minutes, pages }

    var id: String { rawValue }

    var name: String {
        switch self {
        case .run: "Run"
        case .hike: "Hike"
        case .walk: "Walk"
        case .bike: "Bike"
        case .swim: "Swim"
        case .meditate: "Meditate"
        case .read: "Read"
        case .journal: "Journal"
        }
    }

    var symbol: String {
        switch self {
        case .run: "figure.run"
        case .hike: "figure.hiking"
        case .walk: "figure.walk"
        case .bike: "figure.outdoor.cycle"
        case .swim: "figure.pool.swim"
        case .meditate: "figure.mind.and.body"
        case .read: "book.fill"
        case .journal: "square.and.pencil"
        }
    }

    /// Amounts are stored in miles, yards, minutes or pages.
    var unit: Unit {
        switch self {
        case .run, .hike, .walk, .bike: .miles
        case .swim: .yards
        case .meditate, .read: .minutes
        case .journal: .pages
        }
    }

    /// How much of the activity earns one activity point: roughly equal effort.
    var perPoint: Double {
        switch self {
        case .run, .hike: 1
        case .walk: 2
        case .bike: 3
        case .swim: 400
        case .meditate: 10
        case .read: 20
        case .journal: 1
        }
    }
}

struct ActivityRecord: Equatable {
    var day: Date
    var kind: ActivityKind
    /// In the kind's stored unit (miles, yards, minutes, pages).
    var amount: Double
}

/// A change to an exercise's full daily target.
struct GoalChangeRecord: Equatable {
    var exercise: String
    var day: Date
    var oldTarget: Int
    var newTarget: Int
}

/// "This is getting easy" for one exercise, with the suggested new target.
struct GoalSuggestion: Equatable {
    enum Reason: Equatable {
        case sameTarget(days: Int)
        case bigSets(days: Int)
        case early(days: Int)
    }
    var exercise: String
    var current: Int
    var suggested: Int
    var reason: Reason
}

struct DayRecord: Equatable {
    var date: Date
    var kind: DayKind
    /// The day's goal: exercise id → target, snapshotted when the day started.
    var targets: Counts
    /// How far along the ramp the day was (100 = full targets).
    var rampPercent: Int = 100
}

/// What milestones need to know about an exercise.
struct ExerciseInfo: Equatable {
    var id: String
    var name: String
    /// Full daily target (before any ramp).
    var target: Int
}

struct DayResult: Equatable {
    var status: DayStatus
    var clearedAt: Date?
    var xp: Int
    var totals: Counts
    var freezeUsed: Bool
    var xpParts = XPBreakdown()
}

/// One day's XP, split by where it came from.
struct XPBreakdown: Equatable {
    var reps = 0
    var targets = 0
    var cleared = 0
    var early = 0
    var bestSets = 0
    var newGoal = 0
    var activities = 0
    var total: Int { reps + targets + cleared + early + bestSets + newGoal + activities }
}

struct Milestone: Identifiable, Equatable {
    let id: String
    let title: String
    let symbol: String
}

struct StatsResult: Equatable {
    var totalXP = 0
    var level = 1
    var xpIntoLevel = 0
    var xpForNextLevel = 300
    var streak = 0
    var longestStreak = 0
    var lifetime: Counts = [:]
    var bestEntry: Counts = [:]
    var daysCleared = 0
    var unlockedMilestones: [String] = []
    var freezesBanked = 0
    var lastFreezeAwardDate: Date?
    var days: [Date: DayResult] = [:]
    /// Activity points earned per rest day (after caps).
    var activityPoints: [Date: Double] = [:]
}

// MARK: - Engine

/// All StayFit rules. Pure: no UI, no storage. Every function is deterministic given its inputs.
struct GoalEngine {
    var calendar: Calendar = .current

    static let defaultRampStart = 50
    static let defaultRampWeeks = 7

    /// Share of the full target in a given ramp week: a straight line from `start`% in week 1 to 100% in week `weeks`.
    static func rampPercent(week: Int, start: Int, weeks: Int) -> Int {
        guard weeks > 1, week < weeks else { return 100 }
        let start = min(max(start, 1), 100)
        let step = Double(100 - start) * Double(max(week, 1) - 1) / Double(weeks - 1)
        return min(100, start + Int(step.rounded()))
    }

    /// Every week's percentage, for previews.
    static func rampPlan(start: Int, weeks: Int) -> [Int] {
        (1...max(1, weeks)).map { rampPercent(week: $0, start: start, weeks: weeks) }
    }

    // MARK: Dates

    func startOfDay(_ date: Date) -> Date { calendar.startOfDay(for: date) }

    /// The day a moment belongs to. Reps logged before `dayEndsHour` count for the previous day.
    func logicalDay(for now: Date, dayEndsHour: Int) -> Date {
        let shifted = calendar.date(byAdding: .hour, value: -dayEndsHour, to: now) ?? now
        return calendar.startOfDay(for: shifted)
    }

    /// The moment the logical day starting at `day` ends.
    func dayEnd(for day: Date, dayEndsHour: Int) -> Date {
        let next = addDays(1, to: day)
        return calendar.date(byAdding: .hour, value: dayEndsHour, to: next) ?? next
    }

    func addDays(_ n: Int, to date: Date) -> Date {
        let d = calendar.date(byAdding: .day, value: n, to: startOfDay(date)) ?? date
        return calendar.startOfDay(for: d)
    }

    func daysBetween(_ from: Date, _ to: Date) -> Int {
        calendar.dateComponents([.day], from: startOfDay(from), to: startOfDay(to)).day ?? 0
    }

    /// `minutes` after midnight on the calendar date `day`.
    func time(_ minutes: Int, on day: Date) -> Date {
        calendar.date(byAdding: .minute, value: minutes, to: startOfDay(day)) ?? day
    }

    private func minutesOfDay(_ date: Date) -> Int {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    // MARK: Training-day resolution

    struct Resolution: Equatable {
        var isTrainingDay: Bool
        var nextTrainingDate: Date
    }

    /// Decides whether `today` is a training day and moves `nextTrainingDate` forward.
    /// - A training day that ended with entries schedules the next one 2 days later.
    /// - A training day that passed with no entries shifts to today (the rhythm moves, never breaks).
    func resolve(today: Date, nextTrainingDate: Date, hasEntries: (Date) -> Bool) -> Resolution {
        let today = startOfDay(today)
        var next = startOfDay(nextTrainingDate)
        for _ in 0..<10_000 {
            let gap = daysBetween(next, today)
            if gap < 0 { return Resolution(isTrainingDay: false, nextTrainingDate: next) }
            if gap == 0 { return Resolution(isTrainingDay: true, nextTrainingDate: next) }
            if hasEntries(next) {
                next = addDays(2, to: next)
            } else {
                return Resolution(isTrainingDay: true, nextTrainingDate: today)
            }
        }
        return Resolution(isTrainingDay: true, nextTrainingDate: today)
    }

    /// The first upcoming training day, assuming today goes as it is now.
    /// Reminders cover this day and the following ones, so a skipped (shifted) day still gets reminders.
    func upcomingTrainingStart(today: Date, isTrainingDay: Bool, todayHasEntries: Bool, nextTrainingDate: Date) -> Date {
        if isTrainingDay {
            return addDays(todayHasEntries ? 2 : 1, to: today)
        }
        return max(startOfDay(nextTrainingDate), addDays(1, to: today))
    }

    // MARK: Targets

    func rampWeek(programStart: Date, date: Date) -> Int {
        max(1, daysBetween(programStart, date) / 7 + 1)
    }

    func rampPercent(programStart: Date, date: Date, rampEnabled: Bool,
                     start: Int = GoalEngine.defaultRampStart, weeks: Int = GoalEngine.defaultRampWeeks) -> Int {
        guard rampEnabled else { return 100 }
        return Self.rampPercent(week: rampWeek(programStart: programStart, date: date), start: start, weeks: weeks)
    }

    static func ramped(_ target: Int, percent: Int) -> Int {
        guard target > 0 else { return 0 }
        return max(1, Int((Double(target) * Double(percent) / 100).rounded()))
    }

    /// The day's goal for the given exercises (id → full target).
    func targets(for date: Date, programStart: Date, rampEnabled: Bool,
                 rampStart: Int = GoalEngine.defaultRampStart, rampWeeks: Int = GoalEngine.defaultRampWeeks,
                 exercises: [(id: String, target: Int)]) -> Counts {
        let pct = rampPercent(programStart: programStart, date: date, rampEnabled: rampEnabled, start: rampStart, weeks: rampWeeks)
        var result: Counts = [:]
        for e in exercises where e.target > 0 { result[e.id] = Self.ramped(e.target, percent: pct) }
        return result
    }

    // MARK: Totals

    func totals(of entries: [EntryRecord]) -> Counts {
        var t: Counts = [:]
        for e in entries { t[e.exercise, default: 0] += e.reps }
        for (k, v) in t { t[k] = max(0, v) }
        return t
    }

    static func isCleared(totals: Counts, targets: Counts) -> Bool {
        let goals = targets.filter { $0.value > 0 }
        return !goals.isEmpty && goals.allSatisfy { totals[$0.key, default: 0] >= $0.value }
    }

    /// Fraction of total target reps done, each exercise capped at its target.
    static func completion(totals: Counts, targets: Counts) -> Double {
        let goal = targets.filter { $0.value > 0 }
        guard goal.total > 0 else { return 0 }
        let done = goal.reduce(0) { $0 + min(totals[$1.key, default: 0], $1.value) }
        return Double(done) / Double(goal.total)
    }

    /// The moment the day was (last) cleared, replaying entries in order.
    func clearedAt(entries: [EntryRecord], targets: Counts) -> Date? {
        var running: Counts = [:]
        var cleared: Date?
        for e in entries.sorted(by: { $0.loggedAt < $1.loggedAt }) {
            running[e.exercise, default: 0] += e.reps
            if Self.isCleared(totals: running, targets: targets) {
                if cleared == nil { cleared = e.loggedAt }
            } else {
                cleared = nil
            }
        }
        return cleared
    }

    func finalStatus(totals: Counts, targets: Counts) -> DayStatus {
        if Self.isCleared(totals: totals, targets: targets) { return .cleared }
        if Self.completion(totals: totals, targets: targets) >= 0.5 { return .partial }
        return .missed
    }

    // MARK: Pace

    func paceFraction(at now: Date, day: Date, startMinutes: Int, endMinutes: Int) -> Double {
        let start = time(startMinutes, on: day)
        let end = time(endMinutes, on: day)
        let span = end.timeIntervalSince(start)
        guard span > 0 else { return now >= end ? 1 : 0 }
        return min(1, max(0, now.timeIntervalSince(start) / span))
    }

    func expected(targets: Counts, fraction: Double) -> Counts {
        targets.mapValues { min($0, max(0, Int((Double($0) * fraction).rounded(.down)))) }
    }

    func isOnPace(totals: Counts, expected: Counts) -> Bool {
        expected.allSatisfy { totals[$0.key, default: 0] >= $0.value }
    }

    // MARK: Levels

    static func xpToAdvance(from level: Int) -> Int { 300 + 100 * (level - 1) }

    // MARK: XP rules
    // Bonuses are half flat, half scaled to the goal, so bigger goals earn more without small goals earning nothing.

    static let xpPerRep = 1
    static let earlyHour = 18
    static let bestSetXP = 20
    static let achievementXP = 50

    /// Hitting one exercise's target: 10 + 10% of that target.
    static func targetBonus(target: Int) -> Int { 10 + target / 10 }
    /// Hitting every target: 50 + 25% of the day's total target.
    static func clearBonus(totalTarget: Int) -> Int { 50 + totalTarget / 4 }
    /// Hitting every target before 6 PM: 10 + 5% of the day's total target.
    static func earlyBonus(totalTarget: Int) -> Int { 10 + totalTarget / 20 }

    /// After raising a target above your best-ever target, that exercise's reps earn this much extra…
    static let newGoalBonusPercent = 25
    /// …for this many days.
    static let newGoalDays = 14

    func dayXP(totals: Counts, targets: Counts, clearedAt: Date?, bestSetBonus: Int, newGoalBonus: Int = 0) -> XPBreakdown {
        var b = XPBreakdown()
        b.reps = totals.values.reduce(0, +) * Self.xpPerRep
        for (id, target) in targets where target > 0 && totals[id, default: 0] >= target {
            b.targets += Self.targetBonus(target: target)
        }
        if let c = clearedAt {
            let totalTarget = targets.values.reduce(0, +)
            b.cleared = Self.clearBonus(totalTarget: totalTarget)
            if calendar.component(.hour, from: c) < Self.earlyHour { b.early = Self.earlyBonus(totalTarget: totalTarget) }
        }
        b.bestSets = bestSetBonus
        b.newGoal = newGoalBonus
        return b
    }

    // MARK: Rest-day activities

    /// One activity point is worth this share of a full training day…
    static let activityPointPercent = 5
    /// …but never less than this.
    static let activityPointMinXP = 8
    static let maxPointsPerActivity = 5.0
    static let maxPointsPerDay = 8.0

    /// XP for a full day at these targets, done before 6 PM (no best sets or bonuses).
    static func fullDayXP(targets: Counts) -> Int {
        let total = targets.values.reduce(0, +)
        guard total > 0 else { return 0 }
        return total * xpPerRep + targets.values.reduce(0) { $0 + targetBonus(target: $1) }
            + clearBonus(totalTarget: total) + earlyBonus(totalTarget: total)
    }

    static func activityPointXP(fullDay: Int) -> Int {
        max(activityPointMinXP, fullDay * activityPointPercent / 100)
    }

    /// Points for one activity's total for the day, capped per activity.
    static func activityPoints(_ kind: ActivityKind, amount: Double) -> Double {
        min(maxPointsPerActivity, max(0, amount) / kind.perPoint)
    }

    /// Points for a whole day, capped per activity and per day.
    static func activityDayPoints(_ amounts: [ActivityKind: Double]) -> Double {
        min(maxPointsPerDay, amounts.reduce(0) { $0 + activityPoints($1.key, amount: $1.value) })
    }

    static func activityXP(points: Double, pointXP: Int) -> Int {
        Int((points * Double(pointXP)).rounded())
    }

    // MARK: Raising goals

    /// A target raised by `percent`, rounded up, by at least 1 rep. Targets of 20+ round up to a multiple of 5.
    static func raisedTarget(_ target: Int, percent: Int) -> Int {
        var next = max(target + 1, Int((Double(target) * Double(100 + percent) / 100).rounded(.up)))
        if target >= 20 { next = ((next + 4) / 5) * 5 }
        return min(next, 9999)
    }

    /// Raises that count: each one above that exercise's highest target so far. Lowering and re-raising doesn't count.
    func qualifyingRaises(_ changes: [GoalChangeRecord]) -> [GoalChangeRecord] {
        var best: [String: Int] = [:]
        var out: [GoalChangeRecord] = []
        for c in changes.sorted(by: { $0.day < $1.day }) {
            let high = best[c.exercise] ?? c.oldTarget
            if c.newTarget > high {
                out.append(c)
                best[c.exercise] = c.newTarget
            } else {
                best[c.exercise] = max(high, c.oldTarget)
            }
        }
        return out
    }

    static let easyStreakDays = 30
    static let bigSetShare = 0.6
    static let bigSetDays = 3
    static let earlyDays = 10
    static let lookbackDays = 14

    /// Exercises whose goal looks too easy, checked at full targets only (not during a ramp):
    /// the same target hit 30 training days running, one set covering 60%+ of it on 3+ of the last 14 days,
    /// or the target done before noon on 10+ of the last 14 training days.
    func goalSuggestions(days: [DayRecord], entries: [EntryRecord], exercises: [ExerciseInfo], today: Date,
                         raisePercent: Int = 10) -> [GoalSuggestion] {
        let today = startOfDay(today)
        let byDay = Dictionary(grouping: entries, by: { startOfDay($0.day) })
        let training = days.filter { $0.kind == .training && startOfDay($0.date) <= today && byDay[startOfDay($0.date)] != nil }
            .sorted { $0.date > $1.date }
        var out: [GoalSuggestion] = []
        for e in exercises where e.target > 0 {
            let atTarget = training.filter { $0.targets[e.id] == e.target && $0.rampPercent >= 100 }
            func met(_ d: DayRecord) -> Bool { totals(of: byDay[startOfDay(d.date)] ?? [])[e.id, default: 0] >= e.target }

            var streak = 0
            for d in training {
                if startOfDay(d.date) == today && !met(d) { continue }
                guard d.targets[e.id] == e.target, d.rampPercent >= 100, met(d) else { break }
                streak += 1
            }
            let recentStart = addDays(-(Self.lookbackDays - 1), to: today)
            let threshold = Int((Double(e.target) * Self.bigSetShare).rounded(.up))
            let bigSetDays = atTarget.filter { startOfDay($0.date) >= recentStart }.filter { d in
                (byDay[startOfDay(d.date)] ?? []).contains { $0.exercise == e.id && $0.kind == .add && $0.reps >= threshold }
            }.count
            let earlyDays = atTarget.prefix(Self.lookbackDays).filter { d in
                let list = (byDay[startOfDay(d.date)] ?? []).filter { $0.exercise == e.id }
                guard let done = clearedAt(entries: list, targets: [e.id: e.target]) else { return false }
                return startOfDay(done) == startOfDay(d.date) && calendar.component(.hour, from: done) < 12
            }.count

            let reason: GoalSuggestion.Reason?
            if streak >= Self.easyStreakDays { reason = .sameTarget(days: streak) }
            else if bigSetDays >= Self.bigSetDays { reason = .bigSets(days: bigSetDays) }
            else if earlyDays >= Self.earlyDays { reason = .early(days: earlyDays) }
            else { reason = nil }
            if let reason {
                out.append(GoalSuggestion(exercise: e.id, current: e.target,
                                          suggested: Self.raisedTarget(e.target, percent: raisePercent), reason: reason))
            }
        }
        return out
    }

    static func level(forXP xp: Int) -> (level: Int, into: Int, needed: Int) {
        var level = 1
        var remaining = max(0, xp)
        while remaining >= xpToAdvance(from: level) {
            remaining -= xpToAdvance(from: level)
            level += 1
        }
        return (level, remaining, xpToAdvance(from: level))
    }

    // MARK: Milestones

    static let fixedMilestones: [Milestone] = [
        Milestone(id: "clear1", title: "First day cleared", symbol: "checkmark.seal.fill"),
        Milestone(id: "clear3", title: "3 days cleared", symbol: "3.circle.fill"),
        Milestone(id: "clear10", title: "10 days cleared", symbol: "10.circle.fill"),
        Milestone(id: "clear25", title: "25 days cleared", symbol: "25.circle.fill"),
        Milestone(id: "clear50", title: "50 days cleared", symbol: "50.circle.fill"),
        Milestone(id: "clear100", title: "100 days cleared", symbol: "trophy.fill"),
        Milestone(id: "streak5", title: "5-day streak", symbol: "flame"),
        Milestone(id: "streak10", title: "10-day streak", symbol: "flame.fill"),
        Milestone(id: "streak25", title: "25-day streak", symbol: "flame.circle.fill"),
        Milestone(id: "fullTarget", title: "Cleared at full targets", symbol: "star.fill"),
        Milestone(id: "earlyBird", title: "Early bird: a set before 7 AM", symbol: "alarm.fill"),
        Milestone(id: "beforeNine", title: "Cleared before 9 AM", symbol: "sun.horizon.fill"),
        Milestone(id: "beforeNoon", title: "Cleared before noon", symbol: "sunrise.fill"),
        Milestone(id: "buzzer", title: "Buzzer beater: cleared in the last hour", symbol: "timer"),
        Milestone(id: "raise1", title: "Raised the bar", symbol: "arrow.up.circle.fill"),
        Milestone(id: "raise3", title: "Raised the bar 3 times", symbol: "arrow.up.forward.circle.fill"),
        Milestone(id: "double", title: "Doubled a starting target", symbol: "2.circle.fill"),
        Milestone(id: "act1", title: "Active rest: a rest-day activity", symbol: "leaf.fill"),
        Milestone(id: "act10", title: "10 active rest days", symbol: "leaf.circle.fill"),
        Milestone(id: "run26", title: "A marathon's worth: 26.2 miles run", symbol: "figure.run"),
        Milestone(id: "walk100", title: "100 miles walked", symbol: "figure.walk"),
        Milestone(id: "read600", title: "10 hours of reading", symbol: "book.fill"),
        Milestone(id: "meditate10", title: "Meditated on 10 days", symbol: "figure.mind.and.body"),
    ]

    static let lifetimeMultiples = [10, 50, 100]
    static let bestSetPercents = [15, 20, 25]

    /// Reps needed in one set for a best-set badge: a share of the daily target, rounded up.
    /// Each tier needs at least one more rep than the tier before, so small targets don't get duplicate badges
    /// (a target of 10 gives 2, 3, 4 rather than 2, 2, 3).
    static func bestSetThreshold(target: Int, percent: Int) -> Int {
        var previous = 0
        for p in bestSetPercents {
            let raw = max(1, Int((Double(target) * Double(p) / 100).rounded(.up)))
            let value = max(raw, previous + 1)
            if p == percent { return value }
            previous = value
        }
        return max(1, Int((Double(target) * Double(percent) / 100).rounded(.up)))
    }

    /// Every milestone, including per-exercise ones (lifetime totals and best single set), scaled to each target.
    static func milestones(exercises: [ExerciseInfo]) -> [Milestone] {
        var list = fixedMilestones
        for e in exercises where e.target > 0 {
            for m in lifetimeMultiples {
                list.append(Milestone(id: "life-\(e.id)-\(m)",
                                      title: "\((e.target * m).formatted()) \(e.name.lowercased())",
                                      symbol: "sum"))
            }
            for p in bestSetPercents {
                list.append(Milestone(id: "set-\(e.id)-\(p)",
                                      title: "\(bestSetThreshold(target: e.target, percent: p)) \(e.name.lowercased()) in one set",
                                      symbol: p == 15 ? "bolt" : p == 20 ? "bolt.fill" : "bolt.circle.fill"))
            }
        }
        return list
    }

    // MARK: Full stats recompute

    /// Recomputes every derived number from days and entries.
    /// `today` is the current logical day: its goal stays `inProgress` until cleared or the day ends.
    func computeStats(days: [DayRecord], entries: [EntryRecord], exercises: [ExerciseInfo],
                      lastCallMinutes: Int, today: Date, goalChanges: [GoalChangeRecord] = [],
                      activities: [ActivityRecord] = []) -> StatsResult {
        let today = startOfDay(today)
        var result = StatsResult()
        let raises = qualifyingRaises(goalChanges)
        let entriesByDay = Dictionary(grouping: entries, by: { startOfDay($0.day) })

        // Biggest-single-set bonus: replay all "add" entries chronologically.
        var best: Counts = [:]
        var bonusByDay: [Date: Int] = [:]
        for e in entries.filter({ $0.kind == .add }).sorted(by: { $0.loggedAt < $1.loggedAt }) {
            let prev = best[e.exercise, default: 0]
            if e.reps > prev {
                if prev > 0 { bonusByDay[startOfDay(e.day), default: 0] += Self.bestSetXP }
                best[e.exercise] = e.reps
            }
        }
        result.bestEntry = best

        for (_, list) in entriesByDay {
            for (k, v) in totals(of: list) { result.lifetime[k, default: 0] += v }
        }

        var streak = 0, longest = 0, freezes = 0, cleared = 0
        var lastAward: Date?
        var flags = Set<String>()
        var dayXPTotal = 0

        for day in days.sorted(by: { $0.date < $1.date }) {
            let date = startOfDay(day.date)
            let list = entriesByDay[date] ?? []
            let t = totals(of: list)

            if day.kind == .rest {
                result.days[date] = DayResult(status: .rest, clearedAt: nil, xp: 0, totals: t, freezeUsed: false)
                continue
            }
            // A past training day with no entries was shifted, not missed.
            if list.isEmpty && date < today { continue }

            let clearedTime = clearedAt(entries: list, targets: day.targets)
            let status: DayStatus = date < today
                ? finalStatus(totals: t, targets: day.targets)
                : (clearedTime != nil ? .cleared : .inProgress)

            // XP.
            var newGoal = 0
            for (id, reps) in t where reps > 0 {
                // The latest raise for this exercise within the bonus window, if today's goal includes the raised target.
                let active = raises.last {
                    $0.exercise == id && startOfDay($0.day) <= date && date < addDays(Self.newGoalDays, to: startOfDay($0.day))
                }
                if let r = active, day.targets[id, default: 0] >= Self.ramped(r.newTarget, percent: day.rampPercent) {
                    newGoal += reps * Self.newGoalBonusPercent / 100
                }
            }
            let parts = dayXP(totals: t, targets: day.targets, clearedAt: clearedTime, bestSetBonus: bonusByDay[date] ?? 0,
                              newGoalBonus: newGoal)
            let xp = parts.total
            dayXPTotal += xp

            // Time-of-day achievements (only moments on the day's own calendar date count).
            if list.contains(where: { $0.kind == .add && startOfDay($0.loggedAt) == date
                                        && calendar.component(.hour, from: $0.loggedAt) < 7 }) {
                flags.insert("earlyBird")
            }

            var freezeUsed = false
            switch status {
            case .cleared:
                streak += 1
                cleared += 1
                if cleared % 7 == 0 {
                    freezes = min(2, freezes + 1)
                    lastAward = date
                }
                if day.rampPercent >= 100 { flags.insert("fullTarget") }
                if let c = clearedTime, startOfDay(c) == date {
                    let m = minutesOfDay(c)
                    if m < 9 * 60 { flags.insert("beforeNine") }
                    if m < 12 * 60 { flags.insert("beforeNoon") }
                    if m >= lastCallMinutes - 60 && m <= lastCallMinutes { flags.insert("buzzer") }
                }
            case .partial, .inProgress, .rest:
                break
            case .missed:
                if streak > 0 {
                    if freezes > 0 {
                        freezes -= 1
                        freezeUsed = true
                    } else {
                        streak = 0
                    }
                }
            }
            longest = max(longest, streak)
            result.days[date] = DayResult(status: status, clearedAt: clearedTime, xp: xp, totals: t, freezeUsed: freezeUsed,
                                          xpParts: parts)
        }

        // Rest-day activities: extra XP on days that aren't training days. They don't touch the streak.
        let training = days.filter { $0.kind == .training }.sorted { $0.date < $1.date }
        let trainingDates = Set(training.map { startOfDay($0.date) }.filter { $0 == today || entriesByDay[$0] != nil })
        let currentTargets = Dictionary(exercises.filter { $0.target > 0 }.map { ($0.id, $0.target) }, uniquingKeysWith: { a, _ in a })
        var activityTotals: [ActivityKind: Double] = [:]
        var activityDays: [ActivityKind: Int] = [:]
        var activeRestDays = 0
        for (date, list) in Dictionary(grouping: activities, by: { startOfDay($0.day) })
        where date <= today && !trainingDates.contains(date) {
            var amounts: [ActivityKind: Double] = [:]
            for a in list { amounts[a.kind, default: 0] += a.amount }
            let points = Self.activityDayPoints(amounts)
            guard points > 0 else { continue }
            // Valued against the goal of the latest training day so far (or the current goal).
            let targets = training.last { startOfDay($0.date) <= date }?.targets ?? currentTargets
            let xp = Self.activityXP(points: points, pointXP: Self.activityPointXP(fullDay: Self.fullDayXP(targets: targets)))
            dayXPTotal += xp
            var parts = XPBreakdown()
            parts.activities = xp
            result.days[date] = DayResult(status: .rest, clearedAt: nil, xp: xp, totals: [:], freezeUsed: false, xpParts: parts)
            result.activityPoints[date] = points
            activeRestDays += 1
            for (k, v) in amounts where v > 0 {
                activityTotals[k, default: 0] += v
                activityDays[k, default: 0] += 1
            }
        }

        result.streak = streak
        result.longestStreak = longest
        result.daysCleared = cleared
        result.freezesBanked = freezes
        result.lastFreezeAwardDate = lastAward

        // Milestones.
        var ids: [String] = []
        if cleared >= 1 { ids.append("clear1") }
        for n in [3, 10, 25, 50, 100] where cleared >= n { ids.append("clear\(n)") }
        for n in [5, 10, 25] where longest >= n { ids.append("streak\(n)") }
        for f in ["fullTarget", "earlyBird", "beforeNine", "beforeNoon", "buzzer"] where flags.contains(f) { ids.append(f) }
        if raises.count >= 1 { ids.append("raise1") }
        if raises.count >= 3 { ids.append("raise3") }
        // Doubled: some exercise's target reached twice where it started (its first recorded target).
        let firstTarget = Dictionary(goalChanges.sorted { $0.day < $1.day }.map { ($0.exercise, $0.oldTarget) },
                                     uniquingKeysWith: { first, _ in first })
        if goalChanges.contains(where: { c in firstTarget[c.exercise].map { $0 > 0 && c.newTarget >= 2 * $0 } ?? false }) {
            ids.append("double")
        }
        for e in exercises where e.target > 0 {
            for m in Self.lifetimeMultiples where result.lifetime[e.id, default: 0] >= e.target * m {
                ids.append("life-\(e.id)-\(m)")
            }
            for p in Self.bestSetPercents where best[e.id, default: 0] >= Self.bestSetThreshold(target: e.target, percent: p) {
                ids.append("set-\(e.id)-\(p)")
            }
        }
        if activeRestDays >= 1 { ids.append("act1") }
        if activeRestDays >= 10 { ids.append("act10") }
        if activityTotals[.run, default: 0] >= 26.2 { ids.append("run26") }
        if activityTotals[.walk, default: 0] >= 100 { ids.append("walk100") }
        if activityTotals[.read, default: 0] >= 600 { ids.append("read600") }
        if activityDays[.meditate, default: 0] >= 10 { ids.append("meditate10") }
        result.unlockedMilestones = ids

        result.totalXP = dayXPTotal + Self.achievementXP * ids.count
        let lv = Self.level(forXP: result.totalXP)
        result.level = lv.level
        result.xpIntoLevel = lv.into
        result.xpForNextLevel = lv.needed
        return result
    }
}

// MARK: - Level titles

struct LevelTitle: Identifiable, Hashable {
    let level: Int
    let title: String
    var id: String { title }
}

extension GoalEngine {
    /// Titles you can show under your name, unlocked by level.
    static let levelTitles: [LevelTitle] = [
        LevelTitle(level: 1, title: "Fresh Start"),
        LevelTitle(level: 2, title: "Warm-Up Hero"),
        LevelTitle(level: 3, title: "Rep Rookie"),
        LevelTitle(level: 5, title: "Daily Grinder"),
        LevelTitle(level: 7, title: "Iron Habit"),
        LevelTitle(level: 10, title: "Bar Brawler"),
        LevelTitle(level: 13, title: "Rep Machine"),
        LevelTitle(level: 16, title: "Pushup Prodigy"),
        LevelTitle(level: 20, title: "Calisthenics Queen"),
        LevelTitle(level: 25, title: "Gravity Defier"),
        LevelTitle(level: 30, title: "Unstoppable"),
        LevelTitle(level: 35, title: "Bodyweight Boss"),
        LevelTitle(level: 40, title: "Living Legend"),
        LevelTitle(level: 50, title: "Mythic"),
        LevelTitle(level: 75, title: "Immortal"),
        LevelTitle(level: 100, title: "Rep God"),
    ]

    static func unlockedTitles(level: Int) -> [LevelTitle] {
        levelTitles.filter { $0.level <= level }
    }

    /// The chosen title if it's unlocked, otherwise the newest unlocked one.
    static func displayTitle(chosen: String?, level: Int) -> String {
        let unlocked = unlockedTitles(level: level)
        if let chosen, unlocked.contains(where: { $0.title == chosen }) { return chosen }
        return unlocked.last?.title ?? levelTitles[0].title
    }

    /// The next level that unlocks a new title, if any.
    static func nextTitleLevel(after level: Int) -> Int? {
        levelTitles.first { $0.level > level }?.level
    }
}
