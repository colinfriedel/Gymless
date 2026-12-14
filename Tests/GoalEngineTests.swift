import XCTest

final class GoalEngineTests: XCTestCase {
    var engine: GoalEngine!
    var cal: Calendar!

    let pull = "pull", push = "push", core = "core"
    let t1: Counts = ["pull": 50, "push": 100, "core": 50]
    let full: Counts = ["pull": 100, "push": 200, "core": 100]
    lazy var exercises: [ExerciseInfo] = [
        ExerciseInfo(id: pull, name: "Pullups", target: 100),
        ExerciseInfo(id: push, name: "Pushups", target: 200),
        ExerciseInfo(id: core, name: "Situps", target: 100),
    ]

    override func setUp() {
        cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        engine = GoalEngine(calendar: cal)
    }

    func d(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    func entry(_ day: Int, _ ex: String, _ reps: Int, hour: Int = 12, minute: Int = 0, kind: EntryKind = .add) -> EntryRecord {
        EntryRecord(day: d(day), exercise: ex, reps: reps, kind: kind, loggedAt: d(day, hour, minute))
    }

    func clearEntries(_ day: Int, targets: Counts? = nil, hour: Int = 15, minute: Int = 0) -> [EntryRecord] {
        (targets ?? t1).sorted { $0.key < $1.key }.map { entry(day, $0.key, $0.value, hour: hour, minute: minute) }
    }

    func days(_ list: [Int], targets: Counts? = nil, rampPercent: Int = 50) -> [DayRecord] {
        list.map { DayRecord(date: d($0), kind: .training, targets: targets ?? t1, rampPercent: rampPercent) }
    }

    func stats(_ days: [DayRecord], _ entries: [EntryRecord], today: Int, lastCall: Int = 1230) -> StatsResult {
        engine.computeStats(days: days, entries: entries, exercises: exercises, lastCallMinutes: lastCall, today: d(today))
    }

    // MARK: Training-day resolution

    func testTodayIsTrainingDay() {
        XCTAssertEqual(engine.resolve(today: d(4), nextTrainingDate: d(4)) { _ in false },
                       .init(isTrainingDay: true, nextTrainingDate: d(4)))
    }

    func testDayAfterTrainingIsRest() {
        XCTAssertEqual(engine.resolve(today: d(5), nextTrainingDate: d(4)) { $0 == self.d(4) },
                       .init(isTrainingDay: false, nextTrainingDate: d(6)))
    }

    func testTwoDaysAfterTrainingIsTraining() {
        XCTAssertEqual(engine.resolve(today: d(6), nextTrainingDate: d(4)) { $0 == self.d(4) },
                       .init(isTrainingDay: true, nextTrainingDate: d(6)))
    }

    func testSkippedDayShiftsToToday() {
        XCTAssertEqual(engine.resolve(today: d(5), nextTrainingDate: d(4)) { _ in false },
                       .init(isTrainingDay: true, nextTrainingDate: d(5)))
    }

    func testLongGapShiftsToToday() {
        XCTAssertEqual(engine.resolve(today: d(9), nextTrainingDate: d(4)) { $0 == self.d(4) },
                       .init(isTrainingDay: true, nextTrainingDate: d(9)))
    }

    func testRestDayLoggingThenRhythmFromThere() {
        let has: (Date) -> Bool = { $0 == self.d(4) || $0 == self.d(5) }
        XCTAssertEqual(engine.resolve(today: d(6), nextTrainingDate: d(5), hasEntries: has),
                       .init(isTrainingDay: false, nextTrainingDate: d(7)))
        XCTAssertEqual(engine.resolve(today: d(7), nextTrainingDate: d(5), hasEntries: has),
                       .init(isTrainingDay: true, nextTrainingDate: d(7)))
    }

    func testDayEndsHour() {
        XCTAssertEqual(engine.logicalDay(for: d(5, 2, 30), dayEndsHour: 3), d(4))
        XCTAssertEqual(engine.logicalDay(for: d(5, 3, 0), dayEndsHour: 3), d(5))
        XCTAssertEqual(engine.logicalDay(for: d(5, 0, 30), dayEndsHour: 0), d(5))
        XCTAssertEqual(engine.dayEnd(for: d(4), dayEndsHour: 3), d(5, 3))
    }

    // MARK: Targets and ramp

    let fullList: [(id: String, target: Int)] = [("pull", 100), ("push", 200), ("core", 100)]

    func testRampIsOffMeansFullTargets() {
        XCTAssertEqual(engine.targets(for: d(1), programStart: d(1), rampEnabled: false, exercises: fullList), full)
    }

    func testRampPercentsByWeek() {
        let start = d(1)
        XCTAssertEqual(engine.targets(for: d(1), programStart: start, rampEnabled: true, exercises: fullList), t1)
        XCTAssertEqual(engine.targets(for: d(7), programStart: start, rampEnabled: true, exercises: fullList), t1)
        XCTAssertEqual(engine.targets(for: d(8), programStart: start, rampEnabled: true, exercises: fullList),
                       ["pull": 58, "push": 116, "core": 58])
        XCTAssertEqual(engine.targets(for: d(1 + 35), programStart: start, rampEnabled: true, exercises: fullList),
                       ["pull": 92, "push": 184, "core": 92])
        XCTAssertEqual(engine.targets(for: d(1 + 42), programStart: start, rampEnabled: true, exercises: fullList), full)
        XCTAssertEqual(engine.targets(for: d(1 + 200), programStart: start, rampEnabled: true, exercises: fullList), full)
    }

    func testRampWorksForAnyTarget() {
        XCTAssertEqual(GoalEngine.ramped(30, percent: 50), 15)
        XCTAssertEqual(GoalEngine.ramped(1, percent: 50), 1)
        XCTAssertEqual(GoalEngine.ramped(25, percent: 95), 24)
    }

    func testAnyNumberOfExercises() {
        let goal: Counts = ["a": 10]
        XCTAssertTrue(GoalEngine.isCleared(totals: ["a": 10], targets: goal))
        let five: Counts = ["a": 1, "b": 1, "c": 1, "d": 1, "e": 1]
        XCTAssertFalse(GoalEngine.isCleared(totals: ["a": 1, "b": 1, "c": 1, "d": 1], targets: five))
        XCTAssertFalse(GoalEngine.isCleared(totals: [:], targets: [:]), "An empty goal is never cleared")
    }

    // MARK: Pace

    func testPace() {
        let f = engine.paceFraction(at: d(4, 15, 15), day: d(4), startMinutes: 600, endMinutes: 1230)
        XCTAssertEqual(f, 0.5, accuracy: 0.0001)
        XCTAssertEqual(engine.expected(targets: t1, fraction: f), ["pull": 25, "push": 50, "core": 25])
        XCTAssertEqual(engine.paceFraction(at: d(4, 8), day: d(4), startMinutes: 600, endMinutes: 1230), 0)
        XCTAssertEqual(engine.paceFraction(at: d(4, 22), day: d(4), startMinutes: 600, endMinutes: 1230), 1)
        XCTAssertTrue(engine.isOnPace(totals: ["pull": 25, "push": 60, "core": 30], expected: ["pull": 25, "push": 50, "core": 25]))
        XCTAssertFalse(engine.isOnPace(totals: ["pull": 25, "push": 40, "core": 30], expected: ["pull": 25, "push": 50, "core": 25]))
    }

    func testCorrectionLowersTotal() {
        XCTAssertEqual(engine.totals(of: [entry(4, push, 30), entry(4, push, -10, kind: .correction)])[push], 20)
    }

    // MARK: XP

    func testXPForPartialDay() {
        let r = stats(days([4]), [entry(4, pull, 50), entry(4, push, 10)], today: 4)
        XCTAssertEqual(r.days[d(4)]?.xp, 75) // 60 reps + pull target (10 + 10% of 50)
        XCTAssertEqual(r.days[d(4)]?.status, .inProgress)
    }

    func testXPForClearedBefore6PM() {
        let r = stats(days([4]), clearEntries(4, hour: 15), today: 4)
        // 200 reps + targets (15 + 20 + 15) + all cleared (50 + 25% of 200) + early (10 + 5% of 200)
        XCTAssertEqual(r.days[d(4)]?.xp, 370)
        XCTAssertEqual(r.days[d(4)]?.xpParts, XPBreakdown(reps: 200, targets: 50, cleared: 100, early: 20, bestSets: 0))
        XCTAssertEqual(r.days[d(4)]?.status, .cleared)
        // Achievements: first day cleared, plus each exercise was logged as one set of half its full target,
        // which clears all three best-set badges (15/20/25% of the full target) for every exercise.
        var expected: Set<String> = ["clear1"]
        for ex in [pull, push, core] { for p in [15, 20, 25] { expected.insert("set-\(ex)-\(p)") } }
        XCTAssertEqual(Set(r.unlockedMilestones), expected)
        XCTAssertEqual(r.totalXP, 370 + 10 * 50)
    }

    func testXPForClearedAfter6PMAndBiggestSetBonus() {
        let entries = [entry(4, pull, 10, hour: 10), entry(4, pull, 40, hour: 19),
                       entry(4, push, 100, hour: 19), entry(4, core, 50, hour: 19)]
        let r = stats(days([4]), entries, today: 4)
        XCTAssertEqual(r.days[d(4)]?.xp, 200 + 50 + 100 + 20) // no early bonus; +20 for beating the 10-rep set
        XCTAssertEqual(r.bestEntry[pull], 40)
    }

    func testDeletingEntryUnclears() {
        var entries = clearEntries(4)
        entries.removeLast()
        let r = stats(days([4]), entries, today: 4)
        XCTAssertEqual(r.days[d(4)]?.status, .inProgress)
        XCTAssertNil(r.days[d(4)]?.clearedAt)
    }

    func testLevels() {
        XCTAssertEqual(GoalEngine.level(forXP: 0).level, 1)
        XCTAssertEqual(GoalEngine.level(forXP: 299).level, 1)
        XCTAssertEqual(GoalEngine.level(forXP: 300).level, 2)
        XCTAssertEqual(GoalEngine.level(forXP: 700).level, 3)
        XCTAssertEqual(GoalEngine.level(forXP: 700).needed, 500)
        XCTAssertEqual(GoalEngine.level(forXP: 6300).level, 10)
    }

    // MARK: Streak

    func testStreakCountsClearedDays() {
        let r = stats(days([1, 3, 5]), clearEntries(1) + clearEntries(3) + clearEntries(5), today: 6)
        XCTAssertEqual(r.streak, 3)
        XCTAssertEqual(r.longestStreak, 3)
    }

    func testPartialKeepsStreakWithoutAdding() {
        let partial = [entry(3, pull, 50), entry(3, push, 60)] // 110 / 200 = 55%
        let r = stats(days([1, 3, 5]), clearEntries(1) + partial + clearEntries(5), today: 6)
        XCTAssertEqual(r.days[d(3)]?.status, .partial)
        XCTAssertEqual(r.streak, 2)
    }

    func testMissedResetsStreakWithoutFreeze() {
        let r = stats(days([1, 3, 5]), clearEntries(1) + [entry(3, pull, 10)] + clearEntries(5), today: 6)
        XCTAssertEqual(r.days[d(3)]?.status, .missed)
        XCTAssertEqual(r.streak, 1)
    }

    func testShiftedDayIsNotMissed() {
        let r = stats(days([1, 3, 4]), clearEntries(1) + clearEntries(4), today: 5)
        XCTAssertNil(r.days[d(3)])
        XCTAssertEqual(r.streak, 2)
    }

    func testTodayInProgressDoesNotBreakStreak() {
        XCTAssertEqual(stats(days([1, 3]), clearEntries(1) + [entry(3, pull, 5)], today: 3).streak, 1)
    }

    func testFreezeEarnedAndUsed() {
        let cleared = [1, 2, 3, 4, 5, 6, 7]
        let entries = cleared.flatMap { clearEntries($0) } + [entry(8, pull, 5)] + clearEntries(9)
        let r = stats(days(cleared + [8, 9]), entries, today: 10)
        XCTAssertEqual(r.days[d(8)]?.freezeUsed, true)
        XCTAssertEqual(r.streak, 8)
        XCTAssertEqual(r.freezesBanked, 0)
    }

    func testFreezesCapAtTwo() {
        let list = Array(1...21)
        XCTAssertEqual(stats(days(list), list.flatMap { clearEntries($0) }, today: 22).freezesBanked, 2)
    }

    // MARK: Achievements

    func testFullTargetsAndLifetime() {
        let r = stats(days([4], targets: full, rampPercent: 100), clearEntries(4, targets: full), today: 4)
        let ids = Set(r.unlockedMilestones)
        XCTAssertTrue(ids.contains("fullTarget"))
        XCTAssertFalse(ids.contains("life-pull-10"), "1,000 pullups not reached yet")
        let ramped = stats(days([4]), clearEntries(4), today: 4)
        XCTAssertFalse(Set(ramped.unlockedMilestones).contains("fullTarget"))
    }

    func testTimeOfDayAchievements() {
        // A set at 6:30 AM and cleared at 8:45 AM.
        let early = [entry(4, pull, 5, hour: 6, minute: 30)] + clearEntries(4, hour: 8, minute: 45)
        let ids = Set(stats(days([4]), early, today: 4).unlockedMilestones)
        XCTAssertTrue(ids.isSuperset(of: ["earlyBird", "beforeNine", "beforeNoon"]))
        XCTAssertFalse(ids.contains("buzzer"))

        // Cleared at 8:00 PM with last call at 8:30 PM.
        let late = Set(stats(days([4]), clearEntries(4, hour: 20), today: 4).unlockedMilestones)
        XCTAssertTrue(late.contains("buzzer"))
        XCTAssertFalse(late.contains("beforeNoon"))
        XCTAssertFalse(late.contains("earlyBird"))
    }

    func testEarlyBirdIgnoresAfterMidnightSets() {
        // A 1 AM set belongs to the previous day (day ends at 3 AM): not an early bird.
        let lateNight = EntryRecord(day: d(4), exercise: pull, reps: 5, kind: .add, loggedAt: d(5, 1))
        XCTAssertFalse(stats(days([4]), [lateNight], today: 5).unlockedMilestones.contains("earlyBird"))
    }

    func testEveryUnlockableIdHasADefinition() {
        let defined = Set(GoalEngine.milestones(exercises: exercises).map(\.id))
        XCTAssertEqual(defined.count, GoalEngine.milestones(exercises: exercises).count, "ids are unique")
        let early = [entry(4, pull, 5, hour: 6)] + clearEntries(4, targets: full, hour: 8)
        let r = stats(days([4], targets: full, rampPercent: 100), early, today: 4)
        XCTAssertTrue(Set(r.unlockedMilestones).isSubset(of: defined))
    }

    func testLevelTitles() {
        XCTAssertEqual(GoalEngine.displayTitle(chosen: nil, level: 1), "Fresh Start")
        XCTAssertEqual(GoalEngine.displayTitle(chosen: nil, level: 4), "Rep Rookie")
        XCTAssertEqual(GoalEngine.displayTitle(chosen: nil, level: 20), "Calisthenics Queen")
        // Any unlocked title can be chosen over the newest one.
        XCTAssertEqual(GoalEngine.displayTitle(chosen: "Iron Habit", level: 21), "Iron Habit")
        // A locked title falls back to the newest unlocked one.
        XCTAssertEqual(GoalEngine.displayTitle(chosen: "Rep God", level: 6), "Daily Grinder")
        XCTAssertEqual(GoalEngine.nextTitleLevel(after: 7), 10)
        XCTAssertNil(GoalEngine.nextTitleLevel(after: 100))
        XCTAssertEqual(GoalEngine.unlockedTitles(level: 20).count, 9)
    }

    func testBestSetThresholdsNeverRepeat() {
        // 15/20/25% of 10 round up to 2, 2, 3; each tier must need one more rep than the last.
        XCTAssertEqual(GoalEngine.bestSetPercents.map { GoalEngine.bestSetThreshold(target: 10, percent: $0) }, [2, 3, 4])
        XCTAssertEqual(GoalEngine.bestSetPercents.map { GoalEngine.bestSetThreshold(target: 1, percent: $0) }, [1, 2, 3])
        // Larger targets are unchanged.
        XCTAssertEqual(GoalEngine.bestSetPercents.map { GoalEngine.bestSetThreshold(target: 100, percent: $0) }, [15, 20, 25])
        XCTAssertEqual(GoalEngine.bestSetPercents.map { GoalEngine.bestSetThreshold(target: 50, percent: $0) }, [8, 10, 13])
        let titles = GoalEngine.milestones(exercises: [ExerciseInfo(id: "p", name: "Pullups", target: 10)])
            .filter { $0.id.hasPrefix("set-") }.map(\.title)
        XCTAssertEqual(Set(titles).count, 3)
    }

    func testBiggerGoalsEarnMoreBonus() {
        let small = engine.dayXP(totals: [pull: 10], targets: [pull: 10], clearedAt: d(4).addingTimeInterval(12 * 3600), bestSetBonus: 0)
        let big = engine.dayXP(totals: [pull: 100], targets: [pull: 100], clearedAt: d(4).addingTimeInterval(12 * 3600), bestSetBonus: 0)
        XCTAssertEqual(small.total, 10 + 11 + 52 + 10)  // 83
        XCTAssertEqual(big.total, 100 + 20 + 75 + 15)   // 210
    }

    // MARK: Custom ramp

    func testCustomRampPlan() {
        XCTAssertEqual(GoalEngine.rampPlan(start: 50, weeks: 7), [50, 58, 67, 75, 83, 92, 100])
        XCTAssertEqual(GoalEngine.rampPlan(start: 20, weeks: 5), [20, 40, 60, 80, 100])
        XCTAssertEqual(GoalEngine.rampPlan(start: 80, weeks: 2), [80, 100])
        // Past the last week stays at 100.
        XCTAssertEqual(GoalEngine.rampPercent(week: 9, start: 20, weeks: 5), 100)
        // Skipping a week = starting the ramp 7 days earlier.
        XCTAssertEqual(engine.rampPercent(programStart: d(1), date: d(8), rampEnabled: true, start: 20, weeks: 5), 40)
    }

    // MARK: Raising goals

    func testRaisedTarget() {
        XCTAssertEqual(GoalEngine.raisedTarget(10, percent: 10), 11)
        XCTAssertEqual(GoalEngine.raisedTarget(5, percent: 5), 6)       // at least +1
        XCTAssertEqual(GoalEngine.raisedTarget(100, percent: 10), 110)
        XCTAssertEqual(GoalEngine.raisedTarget(100, percent: 3), 105)   // 20+ rounds up to a multiple of 5
        XCTAssertEqual(GoalEngine.raisedTarget(200, percent: 5), 210)
    }

    func testOnlyRaisesAboveBestCount() {
        let changes = [
            GoalChangeRecord(exercise: pull, day: d(1), oldTarget: 100, newTarget: 110),
            GoalChangeRecord(exercise: pull, day: d(2), oldTarget: 110, newTarget: 90),   // lowered
            GoalChangeRecord(exercise: pull, day: d(3), oldTarget: 90, newTarget: 110),   // back up: not a new best
            GoalChangeRecord(exercise: pull, day: d(4), oldTarget: 110, newTarget: 120),  // new best
        ]
        XCTAssertEqual(engine.qualifyingRaises(changes).map(\.newTarget), [110, 120])
    }

    func testNewGoalBonusAndRaiseAchievements() {
        // Pullups raised 50 -> 60 on day 4 (full targets). Day 4 and day 17 are in the 14-day window; day 18 isn't.
        let targets: Counts = [pull: 60]
        let raise = [GoalChangeRecord(exercise: pull, day: d(4), oldTarget: 50, newTarget: 60)]
        let list = [4, 17, 18].map { DayRecord(date: d($0), kind: .training, targets: targets, rampPercent: 100) }
        let entries = [4, 17, 18].map { entry($0, pull, 60) }
        let r = engine.computeStats(days: list, entries: entries, exercises: exercises, lastCallMinutes: 1230,
                                    today: d(18), goalChanges: raise)
        XCTAssertEqual(r.days[d(4)]?.xpParts.newGoal, 15)   // 25% of 60
        XCTAssertEqual(r.days[d(17)]?.xpParts.newGoal, 15)
        XCTAssertEqual(r.days[d(18)]?.xpParts.newGoal, 0)
        XCTAssertTrue(r.unlockedMilestones.contains("raise1"))
        XCTAssertFalse(r.unlockedMilestones.contains("raise3"))
        XCTAssertFalse(r.unlockedMilestones.contains("double"))

        let more = raise + [GoalChangeRecord(exercise: pull, day: d(5), oldTarget: 60, newTarget: 80),
                            GoalChangeRecord(exercise: pull, day: d(6), oldTarget: 80, newTarget: 100)]
        let r2 = engine.computeStats(days: list, entries: entries, exercises: exercises, lastCallMinutes: 1230,
                                     today: d(18), goalChanges: more)
        XCTAssertTrue(r2.unlockedMilestones.contains("raise3"))
        XCTAssertTrue(r2.unlockedMilestones.contains("double"))  // 50 -> 100
    }

    func testNoNewGoalBonusWhenTodayStillHasOldTarget() {
        // Raised after finishing: today's snapshot still has the old target, so no bonus today.
        let raise = [GoalChangeRecord(exercise: pull, day: d(4), oldTarget: 50, newTarget: 60)]
        let list = [DayRecord(date: d(4), kind: .training, targets: [pull: 50], rampPercent: 100)]
        let r = engine.computeStats(days: list, entries: [entry(4, pull, 50)], exercises: exercises, lastCallMinutes: 1230,
                                    today: d(4), goalChanges: raise)
        XCTAssertEqual(r.days[d(4)]?.xpParts.newGoal, 0)
    }

    // MARK: Getting easy?

    func testSuggestsAfterThirtyDaysAtSameTarget() {
        let ex = [ExerciseInfo(id: pull, name: "Pullups", target: 20)]
        let start = d(1)
        let list = (0..<30).map { DayRecord(date: engine.addDays($0, to: start), kind: .training, targets: [pull: 20], rampPercent: 100) }
        // Sets of 5, so the big-set rule doesn't fire; logged at 3 PM, so the early rule doesn't either.
        let entries = list.flatMap { day in (0..<4).map { _ in EntryRecord(day: day.date, exercise: pull, reps: 5, kind: .add,
                                                                          loggedAt: day.date.addingTimeInterval(15 * 3600)) } }
        let today = engine.addDays(29, to: start)
        let s = engine.goalSuggestions(days: list, entries: entries, exercises: ex, today: today)
        XCTAssertEqual(s, [GoalSuggestion(exercise: pull, current: 20, suggested: 25, reason: .sameTarget(days: 30))])
        // 29 days isn't enough.
        XCTAssertTrue(engine.goalSuggestions(days: Array(list.dropFirst()), entries: entries, exercises: ex, today: today).isEmpty)
    }

    func testSuggestsAfterBigSets() {
        let ex = [ExerciseInfo(id: pull, name: "Pullups", target: 10)]
        let list = [10, 11, 12].map { DayRecord(date: d($0), kind: .training, targets: [pull: 10], rampPercent: 100) }
        let entries = [10, 11, 12].flatMap { [entry($0, pull, 6, hour: 15), entry($0, pull, 4, hour: 16)] }
        let s = engine.goalSuggestions(days: list, entries: entries, exercises: ex, today: d(12))
        XCTAssertEqual(s.first?.reason, .bigSets(days: 3))
        XCTAssertEqual(s.first?.suggested, 11)
    }

    func testNoSuggestionsDuringRamp() {
        let ex = [ExerciseInfo(id: pull, name: "Pullups", target: 10)]
        let list = [10, 11, 12].map { DayRecord(date: d($0), kind: .training, targets: [pull: 5], rampPercent: 50) }
        let entries = [10, 11, 12].map { entry($0, pull, 5) }
        XCTAssertTrue(engine.goalSuggestions(days: list, entries: entries, exercises: ex, today: d(12)).isEmpty)
    }

    // MARK: Rest-day activities

    func testActivityPointsAndCaps() {
        XCTAssertEqual(GoalEngine.activityPoints(.run, amount: 3), 3)
        XCTAssertEqual(GoalEngine.activityPoints(.walk, amount: 3), 1.5)
        XCTAssertEqual(GoalEngine.activityPoints(.bike, amount: 12), 4)
        XCTAssertEqual(GoalEngine.activityPoints(.swim, amount: 1000), 2.5)
        XCTAssertEqual(GoalEngine.activityPoints(.meditate, amount: 20), 2)
        XCTAssertEqual(GoalEngine.activityPoints(.read, amount: 30), 1.5)
        XCTAssertEqual(GoalEngine.activityPoints(.journal, amount: 1), 1)
        // 5 points max per activity, 8 per day.
        XCTAssertEqual(GoalEngine.activityPoints(.run, amount: 10), 5)
        XCTAssertEqual(GoalEngine.activityDayPoints([.run: 10, .meditate: 60]), 8)
        XCTAssertEqual(GoalEngine.activityDayPoints([.run: 3, .meditate: 20]), 5)
    }

    func testActivityPointValueScalesWithGoal() {
        // 100 / 200 / 150: 450 reps + 75 + 162 + 32 = 719 → 5% = 35 XP a point.
        let big = GoalEngine.fullDayXP(targets: ["a": 100, "b": 200, "c": 150])
        XCTAssertEqual(big, 719)
        XCTAssertEqual(GoalEngine.activityPointXP(fullDay: big), 35)
        // 10 pullups: 10 + 11 + 52 + 10 = 83 → 4, so the 8 XP floor applies.
        XCTAssertEqual(GoalEngine.activityPointXP(fullDay: GoalEngine.fullDayXP(targets: ["a": 10])), 8)
    }

    func testActivitiesEarnXPOnRestDaysOnly() {
        // Day 2 is a training day, day 3 a rest day. Both have a 3-mile run.
        let list = days([2], targets: full, rampPercent: 100)
        let entries = clearEntries(2, targets: full)
        let runs = [ActivityRecord(day: d(2), kind: .run, amount: 3), ActivityRecord(day: d(3), kind: .run, amount: 3)]
        let r = engine.computeStats(days: list, entries: entries, exercises: exercises, lastCallMinutes: 1230,
                                    today: d(3), activities: runs)
        let point = GoalEngine.activityPointXP(fullDay: GoalEngine.fullDayXP(targets: full))
        XCTAssertEqual(r.days[d(2)]?.xpParts.activities, 0)
        XCTAssertEqual(r.days[d(3)]?.xpParts.activities, 3 * point)
        XCTAssertEqual(r.days[d(3)]?.status, .rest)
        XCTAssertEqual(r.activityPoints[d(3)], 3)
        XCTAssertNil(r.activityPoints[d(2)])
        XCTAssertTrue(r.unlockedMilestones.contains("act1"))
        // Activities never touch the streak.
        let without = engine.computeStats(days: list, entries: entries, exercises: exercises, lastCallMinutes: 1230, today: d(3))
        XCTAssertEqual(r.streak, without.streak)
        XCTAssertEqual(r.totalXP, without.totalXP + 3 * point + GoalEngine.achievementXP)
    }

    func testActivityAchievements() {
        var acts: [ActivityRecord] = []
        for day in 1...10 {
            acts.append(ActivityRecord(day: d(day), kind: .run, amount: 3))
            acts.append(ActivityRecord(day: d(day), kind: .meditate, amount: 10))
            acts.append(ActivityRecord(day: d(day), kind: .read, amount: 60))
            acts.append(ActivityRecord(day: d(day), kind: .walk, amount: 10))
        }
        let r = engine.computeStats(days: [], entries: [], exercises: exercises, lastCallMinutes: 1230, today: d(10),
                                    activities: acts)
        for id in ["act1", "act10", "run26", "walk100", "read600", "meditate10"] {
            XCTAssertTrue(r.unlockedMilestones.contains(id), id)
        }
    }
}
