import Foundation
import SwiftData
import SwiftUI
import WidgetKit

enum AppTab: Hashable { case today, history, friends, settings }

struct Celebration: Identifiable, Equatable {
    let id = UUID()
    let xp: Int
    let streak: Int
}

struct Banner: Identifiable, Equatable {
    let id = UUID()
    let symbol: String
    let text: String
}

@MainActor
@Observable
final class TrainingStore {
    let container: ModelContainer
    let context: ModelContext
    let engine = GoalEngine()

    private(set) var prefs: Preferences
    private(set) var progress: PlayerProgress
    /// Every exercise, removed ones included, in display order.
    private(set) var allExercises: [Exercise] = []

    private(set) var today: Date
    private(set) var isTrainingDay = false
    private(set) var todayRecord: TrainingDay?
    private(set) var todayEntries: [LogEntry] = []
    private(set) var lastResult = StatsResult()

    /// XP earned this week (Monday to Sunday), for the weekly leaderboard.
    var weekXP: Int {
        LeaderboardMath.weekXP(dayXP: lastResult.days.mapValues(\.xp), today: today)
    }
    /// Goals that look too easy right now (before snoozes and timing are applied).
    private(set) var suggestions: [GoalSuggestion] = []
    /// Bumped on every data change so history views re-fetch.
    private(set) var revision = 0

    var selectedTab: AppTab = .today
    var celebration: Celebration?
    var banners: [Banner] = []

    private let defaults = UserDefaults.standard

    init(container: ModelContainer) {
        self.container = container
        context = container.mainContext
        LegacyMigration.runIfNeeded(into: context)

        let engine = GoalEngine()
        let now = engine.logicalDay(for: .now, dayEndsHour: 3)
        if let p = try? context.fetch(FetchDescriptor<Preferences>()).first {
            prefs = p
        } else {
            let p = Preferences(today: now)
            context.insert(p)
            prefs = p
        }
        if let p = try? context.fetch(FetchDescriptor<PlayerProgress>()).first {
            progress = p
        } else {
            let p = PlayerProgress()
            context.insert(p)
            progress = p
        }
        today = now
        try? context.save()
        reloadExercises()
        refresh(announce: false)
    }

    // MARK: - Exercises

    private func reloadExercises() {
        allExercises = (try? context.fetch(FetchDescriptor<Exercise>(sortBy: [SortDescriptor(\.order)]))) ?? []
    }

    var exercises: [Exercise] { allExercises.filter(\.isActive) }

    func exercise(_ id: String) -> Exercise? { allExercises.first { $0.key == id } }

    func name(_ id: String) -> String { exercise(id)?.name ?? "Removed exercise" }

    /// Exercises in today's goal, in display order.
    var todayExercises: [Exercise] {
        let targets = todayTargets
        return exercises.filter { targets[$0.key, default: 0] > 0 }
    }

    func addExercise(name: String, target: Int, symbol: String) {
        let used = Set(exercises.map(\.colorIndex))
        let color = (0..<Theme.palette.count).first { !used.contains($0) } ?? allExercises.count
        let ex = Exercise(name: name, target: max(1, target), order: (allExercises.map(\.order).max() ?? -1) + 1,
                          colorIndex: color, symbol: symbol)
        context.insert(ex)
        reloadExercises()
        targetsChanged()
    }

    func removeExercise(_ ex: Exercise) {
        ex.isActive = false
        reloadExercises()
        targetsChanged()
    }

    func moveExercises(from source: IndexSet, to destination: Int) {
        var list = exercises
        list.move(fromOffsets: source, toOffset: destination)
        for (i, e) in list.enumerated() { e.order = i }
        reloadExercises()
        settingsChanged()
    }

    // MARK: - Today

    var todayTotals: Counts { engine.totals(of: todayEntries.map(\.record)) }

    var todayTargets: Counts { todayRecord?.targets ?? currentTargets(for: today) }

    func entries(for id: String) -> [LogEntry] {
        todayEntries.filter { $0.exerciseID == id }.sorted { $0.loggedAt > $1.loggedAt }
    }

    func lastMovement(for ex: Exercise) -> String {
        let key = ex.key
        var d = FetchDescriptor<LogEntry>(
            predicate: #Predicate { $0.exerciseID == key && $0.kindRaw == "add" },
            sortBy: [SortDescriptor(\.loggedAt, order: .reverse)]
        )
        d.fetchLimit = 1
        let movement = (try? context.fetch(d).first?.movement) ?? ex.name
        return ex.movements.contains(movement) ? movement : ex.name
    }

    func currentTargets(for date: Date) -> Counts {
        engine.targets(for: date, programStart: prefs.programStartDate, rampEnabled: prefs.rampEnabled,
                       rampStart: prefs.rampStartPercent, rampWeeks: prefs.rampWeeks,
                       exercises: exercises.map { ($0.key, $0.target) })
    }

    var rampWeek: Int { engine.rampWeek(programStart: prefs.programStartDate, date: today) }

    var rampPercentToday: Int {
        engine.rampPercent(programStart: prefs.programStartDate, date: today, rampEnabled: prefs.rampEnabled,
                           start: prefs.rampStartPercent, weeks: prefs.rampWeeks)
    }

    var rampFinished: Bool { !prefs.rampEnabled || rampWeek >= prefs.rampWeeks }

    /// The first day of the ramp's last (100%) week.
    var rampEndDate: Date { engine.addDays(7 * (max(1, prefs.rampWeeks) - 1), to: engine.startOfDay(prefs.programStartDate)) }

    /// Moves the ramp forward (positive) or back (negative) by whole weeks. Today's goal follows.
    func shiftRamp(weeks: Int) {
        let target = min(max(rampWeek + weeks, 1), prefs.rampWeeks)
        prefs.programStartDate = engine.addDays(-7 * (target - 1), to: today)
        targetsChanged()
    }

    // MARK: - Raising goals

    func goalChanges() -> [GoalChange] {
        (try? context.fetch(FetchDescriptor<GoalChange>(sortBy: [SortDescriptor(\.day)]))) ?? []
    }

    /// Records a target change. Call after changing `exercise.target`.
    func logGoalChange(_ ex: Exercise, from old: Int, automatic: Bool = false) {
        guard old != ex.target, old > 0 else { return }
        context.insert(GoalChange(exerciseID: ex.key, day: today, oldTarget: old, newTarget: ex.target, automatic: automatic))
    }

    /// Raises a target from tomorrow on (today's goal only changes if nothing is logged yet).
    func raiseTarget(_ ex: Exercise, to new: Int, automatic: Bool = false) {
        let old = ex.target
        guard new > old else { return }
        ex.target = new
        logGoalChange(ex, from: old, automatic: automatic)
        refresh()
    }

    private var snoozed: [String: Date] {
        get { (defaults.dictionary(forKey: "suggestionSnoozes") as? [String: Date]) ?? [:] }
        set { defaults.set(newValue, forKey: "suggestionSnoozes") }
    }

    /// The suggestion to show now: not snoozed, and only once that exercise is done for today (or on a rest day).
    var activeSuggestion: GoalSuggestion? {
        guard prefs.suggestRaises, rampFinished else { return nil }
        let snoozes = snoozed
        let totals = todayTotals
        let targets = todayTargets
        return suggestions.first { s in
            guard exercise(s.exercise)?.isActive == true else { return false }
            if let until = snoozes[s.exercise], until > .now { return false }
            return !isTrainingDay || totals[s.exercise, default: 0] >= targets[s.exercise, default: 0]
        }
    }

    func acceptSuggestion(_ s: GoalSuggestion) {
        guard let ex = exercise(s.exercise) else { return }
        raiseTarget(ex, to: s.suggested)
    }

    /// Hides suggestions for this exercise for two weeks.
    func snoozeSuggestion(_ s: GoalSuggestion) {
        var list = snoozed
        list[s.exercise] = engine.addDays(14, to: .now)
        snoozed = list
        revision += 1
    }

    /// When automatic progression is due (after any ramp has finished).
    var nextProgressionDate: Date? {
        guard prefs.progressionEnabled else { return nil }
        var anchor = engine.startOfDay(prefs.lastProgressionDate ?? today)
        if prefs.rampEnabled { anchor = max(anchor, rampEndDate) }
        return engine.addDays(7 * max(1, prefs.progressionWeeks), to: anchor)
    }

    /// Raises every target if automatic progression is due. Returns true if it did.
    private func applyProgressionIfDue() -> Bool {
        guard let due = nextProgressionDate, today >= due, rampFinished else { return false }
        var names: [String] = []
        for ex in exercises {
            let old = ex.target
            ex.target = GoalEngine.raisedTarget(old, percent: prefs.progressionPercent)
            logGoalChange(ex, from: old, automatic: true)
            names.append("\(ex.name) \(ex.target)")
        }
        prefs.lastProgressionDate = today
        if !names.isEmpty {
            banners.append(Banner(symbol: "chart.line.uptrend.xyaxis", text: "Goals up \(prefs.progressionPercent)%: " + names.joined(separator: ", ")))
        }
        return true
    }

    var paceFraction: Double {
        engine.paceFraction(at: .now, day: today, startMinutes: prefs.paceStartMinutes, endMinutes: prefs.lastCallMinutes)
    }

    var paceExpected: Counts { engine.expected(targets: todayTargets, fraction: paceFraction) }

    /// The most recent finished training day.
    var previousTrainingDay: TrainingDay? {
        let t = today
        var d = FetchDescriptor<TrainingDay>(predicate: #Predicate { $0.date < t && $0.kindRaw == "training" },
                                             sortBy: [SortDescriptor(\.date, order: .reverse)])
        d.fetchLimit = 1
        return try? context.fetch(d).first
    }

    var freezeUsedOnPreviousDay: Bool {
        guard let p = previousTrainingDay else { return false }
        return lastResult.days[engine.startOfDay(p.date)]?.freezeUsed ?? false
    }

    func allDays() -> [TrainingDay] {
        (try? context.fetch(FetchDescriptor<TrainingDay>(sortBy: [SortDescriptor(\.date)]))) ?? []
    }

    func allActivities() -> [ActivityLog] {
        (try? context.fetch(FetchDescriptor<ActivityLog>(sortBy: [SortDescriptor(\.loggedAt)]))) ?? []
    }

    func activities(on date: Date) -> [ActivityLog] {
        let d = engine.startOfDay(date)
        return allActivities().filter { engine.startOfDay($0.day) == d }
    }

    // MARK: - Rest-day activities

    var todayActivities: [ActivityLog] { activities(on: today) }

    /// Today's total per activity.
    var todayActivityAmounts: [ActivityKind: Double] {
        var out: [ActivityKind: Double] = [:]
        for a in todayActivities { if let k = a.kind { out[k, default: 0] += a.amount } }
        return out
    }

    /// What one activity point is worth right now.
    var activityPointXP: Int {
        let targets = previousTrainingDay?.targets ?? currentTargets(for: today)
        return GoalEngine.activityPointXP(fullDay: GoalEngine.fullDayXP(targets: targets))
    }

    var todayActivityPoints: Double { GoalEngine.activityDayPoints(todayActivityAmounts) }

    func addActivity(_ kind: ActivityKind, amount: Double) {
        guard amount > 0 else { return }
        context.insert(ActivityLog(day: today, kind: kind, amount: amount))
        recompute()
    }

    func deleteActivity(_ log: ActivityLog) {
        context.delete(log)
        recompute()
    }

    func allEntries() -> [LogEntry] {
        (try? context.fetch(FetchDescriptor<LogEntry>(sortBy: [SortDescriptor(\.loggedAt)]))) ?? []
    }

    func entries(on date: Date) -> [LogEntry] {
        let day = engine.startOfDay(date)
        return (try? context.fetch(FetchDescriptor<LogEntry>(
            predicate: #Predicate { $0.day == day },
            sortBy: [SortDescriptor(\.loggedAt)]
        ))) ?? []
    }

    var milestones: [Milestone] {
        // Removed exercises keep their milestones only if they have reps logged.
        let lifetime = lastResult.lifetime
        let infos = allExercises.filter { $0.isActive || lifetime[$0.key, default: 0] > 0 }.map(\.info)
        return GoalEngine.milestones(exercises: infos)
    }

    // MARK: - Refresh / day rollover

    /// Re-evaluates which day it is, resolves training/rest, recomputes stats. Safe to call often.
    func refresh(announce: Bool = true) {
        today = engine.logicalDay(for: .now, dayEndsHour: prefs.dayEndsHour)
        if prefs.onboarded && applyProgressionIfDue() { reloadExercises() }
        let daysWithEntries = Set(allEntries().map { engine.startOfDay($0.day) })
        let res = engine.resolve(today: today, nextTrainingDate: prefs.nextTrainingDate) { daysWithEntries.contains($0) }
        prefs.nextTrainingDate = res.nextTrainingDate
        isTrainingDay = res.isTrainingDay

        // Drop training days that passed with no entries (they shifted, not missed).
        for day in allDays() where engine.startOfDay(day.date) < today && !daysWithEntries.contains(engine.startOfDay(day.date)) {
            context.delete(day)
        }

        let existing = allDays().first { engine.startOfDay($0.date) == today }
        if isTrainingDay {
            if let existing {
                existing.kind = .training
                // Until the first rep is logged, keep the goal in step with current settings.
                if !daysWithEntries.contains(today) {
                    existing.targets = currentTargets(for: today)
                    existing.rampPercent = rampPercentToday
                }
                todayRecord = existing
            } else {
                let day = TrainingDay(date: today, kind: .training, targets: currentTargets(for: today),
                                      rampPercent: rampPercentToday)
                context.insert(day)
                todayRecord = day
            }
        } else {
            if let existing { context.delete(existing) }
            todayRecord = nil
        }
        recompute(announce: announce)
    }

    /// Recomputes every derived value, persists, and pushes changes to reminders and the widget.
    func recompute(announce: Bool = true) {
        let wasCleared = todayRecord?.status == .cleared
        let oldLevel = progress.level

        let days = allDays()
        let entries = allEntries()
        todayEntries = entries.filter { engine.startOfDay($0.day) == today }

        let lifetimeSoFar = Dictionary(grouping: entries, by: \.exerciseID)
        let infos = allExercises.filter { $0.isActive || lifetimeSoFar[$0.key] != nil }.map(\.info)
        let result = engine.computeStats(days: days.map(\.record), entries: entries.map(\.record), exercises: infos,
                                         lastCallMinutes: prefs.lastCallMinutes, today: today,
                                         goalChanges: goalChanges().map(\.record),
                                         activities: allActivities().compactMap(\.record))
        lastResult = result
        suggestions = engine.goalSuggestions(days: days.map(\.record), entries: entries.map(\.record),
                                             exercises: exercises.map(\.info), today: today)
        for day in days {
            if let r = result.days[engine.startOfDay(day.date)] {
                day.status = r.status
                day.clearedAt = r.clearedAt
                day.xpEarned = r.xp
            }
        }
        progress.apply(result)
        prefs.freezesBanked = result.freezesBanked
        prefs.lastFreezeAwardDate = result.lastFreezeAwardDate
        try? context.save()
        revision += 1

        var announced = Set(defaults.stringArray(forKey: "announcedMilestones") ?? [])
        if announce {
            let nowCleared = todayRecord?.status == .cleared
            let key = "celebrated-\(Int(today.timeIntervalSince1970))"
            if nowCleared && !wasCleared && !defaults.bool(forKey: key) {
                defaults.set(true, forKey: key)
                celebration = Celebration(xp: todayRecord?.xpEarned ?? 0, streak: progress.streak)
            }
            if progress.level > oldLevel {
                banners.append(Banner(symbol: "arrow.up.circle.fill", text: "Level up! You're Lv \(progress.level)"))
            }
            let all = milestones
            for id in result.unlockedMilestones where !announced.contains(id) {
                if let m = all.first(where: { $0.id == id }) {
                    banners.append(Banner(symbol: m.symbol, text: "Achievement: \(m.title)"))
                }
            }
        }
        // Silent recomputes (launch, import, settings) mark current achievements as already announced.
        announced.formUnion(result.unlockedMilestones)
        defaults.set(Array(announced), forKey: "announcedMilestones")

        Reminders.reschedule(store: self)
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: - Logging

    private func ensureTrainingToday() {
        guard !isTrainingDay else { return }
        // Logging on a rest day turns it into a training day; the rhythm continues from today.
        prefs.nextTrainingDate = today
        refresh(announce: false)
    }

    func add(_ ex: Exercise, reps: Int, movement: String) {
        guard reps != 0 else { return }
        ensureTrainingToday()
        context.insert(LogEntry(day: today, exerciseID: ex.key, movement: movement, reps: reps, loggedAt: .now, kind: .add))
        recompute()
    }

    func setTotal(_ ex: Exercise, total: Int, movement: String) {
        ensureTrainingToday()
        let delta = max(0, total) - todayTotals[ex.key, default: 0]
        guard delta != 0 else { return }
        context.insert(LogEntry(day: today, exerciseID: ex.key, movement: movement, reps: delta, loggedAt: .now, kind: .correction))
        recompute()
    }

    func delete(_ entry: LogEntry) {
        context.delete(entry)
        recompute()
    }

    func update(_ entry: LogEntry, reps: Int) {
        entry.reps = reps
        recompute()
    }

    // MARK: - Schedule changes

    func makeTodayTraining() {
        prefs.nextTrainingDate = today
        refresh()
    }

    func makeTodayRest() {
        prefs.nextTrainingDate = engine.addDays(1, to: today)
        if let day = todayRecord, todayEntries.isEmpty { context.delete(day) }
        refresh()
    }

    /// Call after editing exercises, targets or the ramp: today's goal takes the new targets; past days keep theirs.
    func targetsChanged() {
        if let day = todayRecord {
            day.targets = currentTargets(for: today)
            day.rampPercent = rampPercentToday
        }
        recompute(announce: false)
    }

    func settingsChanged() {
        try? context.save()
        reloadExercises()
        refresh(announce: false)
    }

    // MARK: - Onboarding

    func finishOnboarding(exercises picked: [ExercisePreset], rampUp: Bool, todayIsTraining: Bool) {
        for e in allExercises { context.delete(e) }
        for (i, p) in picked.enumerated() {
            context.insert(Exercise(name: p.name, target: p.target, order: i, colorIndex: i, symbol: p.symbol))
        }
        reloadExercises()
        prefs.rampEnabled = rampUp
        prefs.programStartDate = todayIsTraining ? today : engine.addDays(1, to: today)
        prefs.nextTrainingDate = prefs.programStartDate
        prefs.onboarded = true
        refresh(announce: false)
    }

    // MARK: - Import

    func replaceAll(with backup: Backup) {
        for e in allEntries() { context.delete(e) }
        for d in allDays() { context.delete(d) }
        for e in allExercises { context.delete(e) }
        for g in goalChanges() { context.delete(g) }
        for a in allActivities() { context.delete(a) }
        backup.apply(to: prefs, context: context)
        try? context.save()
        reloadExercises()
        refresh(announce: false)
    }
}
