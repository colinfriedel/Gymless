import Foundation
import SwiftData

enum AppGroup {
    /// Kept from the app's first name so existing installs keep their data.
    static let id = "group.com.colinfriedel.DayBoard"
}

@Model
final class Preferences {
    var programStartDate: Date
    var nextTrainingDate: Date
    var dayEndsHour: Int = 3
    var rampEnabled: Bool = false
    /// Ramp shape: week 1 starts at this share of the full targets…
    var rampStartPercent: Int = 50
    /// …and reaches 100% in this week.
    var rampWeeks: Int = 7
    /// Automatic progression: raise every target by `progressionPercent` every `progressionWeeks` weeks.
    var progressionEnabled: Bool = false
    var progressionPercent: Int = 5
    var progressionWeeks: Int = 2
    var lastProgressionDate: Date?
    /// Show "Getting easy?" cards suggesting bigger goals.
    var suggestRaises: Bool = true
    /// Show the rest-day activities card (run, meditate, read…) for extra XP.
    var activitiesEnabled: Bool = true
    /// Reminder times as minutes after midnight.
    var reminderMinutes: [Int] = [600, 780, 960, 1140]
    var lastCallMinutes: Int = 1230
    var remindersEnabled: Bool = true
    var skipRemindersWhenOnPace: Bool = true
    /// Pace tracking: the "behind pace" line, the pace marker on rings, and skipping reminders when on pace.
    var paceEnabled: Bool = true
    var restDayNote: Bool = false
    var freezesBanked: Int = 0
    var lastFreezeAwardDate: Date?
    var onboarded: Bool = false

    init(today: Date) {
        programStartDate = today
        nextTrainingDate = today
    }

    var paceStartMinutes: Int { reminderMinutes.min() ?? 600 }
}

@Model
final class Exercise {
    @Attribute(.unique) var id: UUID
    var name: String
    /// Full daily target (the ramp, when on, scales this down in the first weeks).
    var target: Int
    var alternates: [String] = []
    var order: Int
    var colorIndex: Int
    var symbol: String
    /// Removed exercises stay so history and lifetime totals keep their names.
    var isActive: Bool = true

    init(id: UUID = UUID(), name: String, target: Int, order: Int, colorIndex: Int, symbol: String, alternates: [String] = []) {
        self.id = id
        self.name = name
        self.target = target
        self.order = order
        self.colorIndex = colorIndex
        self.symbol = symbol
        self.alternates = alternates
    }

    var key: String { id.uuidString }
    var movements: [String] { [name] + alternates }
    var info: ExerciseInfo { ExerciseInfo(id: key, name: name, target: target) }
}

@Model
final class TrainingDay {
    @Attribute(.unique) var date: Date
    var kindRaw: String
    /// JSON of the day's goal: exercise id → target, snapshotted when the day starts.
    var targetsData: Data
    var rampPercent: Int = 100
    var statusRaw: String
    var clearedAt: Date?
    var xpEarned: Int = 0

    init(date: Date, kind: DayKind, targets: Counts, rampPercent: Int) {
        self.date = date
        kindRaw = kind.rawValue
        targetsData = (try? JSONEncoder().encode(targets)) ?? Data()
        self.rampPercent = rampPercent
        statusRaw = kind == .rest ? DayStatus.rest.rawValue : DayStatus.inProgress.rawValue
    }

    var kind: DayKind {
        get { DayKind(rawValue: kindRaw) ?? .training }
        set { kindRaw = newValue.rawValue }
    }

    var status: DayStatus {
        get { DayStatus(rawValue: statusRaw) ?? .inProgress }
        set { statusRaw = newValue.rawValue }
    }

    var targets: Counts {
        get { (try? JSONDecoder().decode(Counts.self, from: targetsData)) ?? [:] }
        set { targetsData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }

    var record: DayRecord { DayRecord(date: date, kind: kind, targets: targets, rampPercent: rampPercent) }
}

@Model
final class LogEntry {
    @Attribute(.unique) var id: UUID
    var day: Date
    var exerciseID: String
    var movement: String
    var reps: Int
    var loggedAt: Date
    var kindRaw: String

    init(id: UUID = UUID(), day: Date, exerciseID: String, movement: String, reps: Int, loggedAt: Date, kind: EntryKind) {
        self.id = id
        self.day = day
        self.exerciseID = exerciseID
        self.movement = movement
        self.reps = reps
        self.loggedAt = loggedAt
        kindRaw = kind.rawValue
    }

    var kind: EntryKind { EntryKind(rawValue: kindRaw) ?? .add }

    var record: EntryRecord {
        EntryRecord(day: day, exercise: exerciseID, reps: reps, kind: kind, loggedAt: loggedAt)
    }
}

/// Cached results of the last stats recompute (fully derivable from days + entries).
@Model
final class PlayerProgress {
    var totalXP: Int = 0
    var level: Int = 1
    var xpIntoLevel: Int = 0
    var xpForNextLevel: Int = 300
    var streak: Int = 0
    var longestStreak: Int = 0
    var daysCleared: Int = 0
    var unlockedMilestones: [String] = []
    var lifetimeData = Data()
    var bestEntryData = Data()

    init() {}

    func apply(_ r: StatsResult) {
        totalXP = r.totalXP
        level = r.level
        xpIntoLevel = r.xpIntoLevel
        xpForNextLevel = r.xpForNextLevel
        streak = r.streak
        longestStreak = r.longestStreak
        daysCleared = r.daysCleared
        unlockedMilestones = r.unlockedMilestones
        lifetimeData = (try? JSONEncoder().encode(r.lifetime)) ?? Data()
        bestEntryData = (try? JSONEncoder().encode(r.bestEntry)) ?? Data()
    }

    var lifetime: Counts { (try? JSONDecoder().decode(Counts.self, from: lifetimeData)) ?? [:] }
    var bestEntry: Counts { (try? JSONDecoder().decode(Counts.self, from: bestEntryData)) ?? [:] }
}

/// A change to an exercise's full daily target. Drives the new-goal XP bonus and the "Raised the bar" achievements.
@Model
final class GoalChange {
    var id: UUID = UUID()
    var exerciseID: String = ""
    /// The logical day of the change.
    var day: Date = Date.now
    var oldTarget: Int = 0
    var newTarget: Int = 0
    var automatic: Bool = false

    init(exerciseID: String, day: Date, oldTarget: Int, newTarget: Int, automatic: Bool) {
        self.exerciseID = exerciseID
        self.day = day
        self.oldTarget = oldTarget
        self.newTarget = newTarget
        self.automatic = automatic
    }

    var record: GoalChangeRecord { GoalChangeRecord(exercise: exerciseID, day: day, oldTarget: oldTarget, newTarget: newTarget) }
}

/// A rest-day activity: a run, a walk, some reading… Extra XP only.
@Model
final class ActivityLog {
    var id: UUID = UUID()
    /// The logical day it counts for.
    var day: Date = Date.now
    var kindRaw: String = ""
    /// Miles, yards, minutes or pages, depending on the kind.
    var amount: Double = 0
    var loggedAt: Date = Date.now

    init(day: Date, kind: ActivityKind, amount: Double, loggedAt: Date = .now) {
        self.day = day
        self.kindRaw = kind.rawValue
        self.amount = amount
        self.loggedAt = loggedAt
    }

    var kind: ActivityKind? { ActivityKind(rawValue: kindRaw) }
    var record: ActivityRecord? { kind.map { ActivityRecord(day: day, kind: $0, amount: amount) } }
}

enum SharedContainer {
    static let schema = Schema([Preferences.self, Exercise.self, TrainingDay.self, LogEntry.self, PlayerProgress.self,
                                GoalChange.self, ActivityLog.self])

    static func makeContainer() -> ModelContainer {
        // The app has a CloudKit entitlement for Friends; the workout store itself must stay local only.
        let shared = ModelConfiguration("StayFit", schema: schema, groupContainer: .identifier(AppGroup.id),
                                        cloudKitDatabase: .none)
        if let c = try? ModelContainer(for: schema, configurations: [shared]) { return c }
        // Fallback if the App Group is unavailable (should not happen on a signed build).
        let local = ModelConfiguration("StayFit", schema: schema, cloudKitDatabase: .none)
        return try! ModelContainer(for: schema, configurations: [local])
    }
}

/// What the lock screen widget shows. Built from the shared store with the same rules as the app.
struct WidgetSnapshot {
    struct Item: Identifiable {
        let id: String
        let name: String
        let total: Int
        let target: Int
    }

    var isTrainingDay: Bool
    var items: [Item]
    var streak: Int
    var nextRefresh: Date

    var progress: Double {
        GoalEngine.completion(totals: Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0.total) }),
                              targets: Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0.target) }))
    }

    static let placeholder = WidgetSnapshot(
        isTrainingDay: true,
        items: [Item(id: "a", name: "Pullups", total: 62, target: 100),
                Item(id: "b", name: "Pushups", total: 120, target: 200),
                Item(id: "c", name: "Situps", total: 40, target: 100)],
        streak: 4,
        nextRefresh: .distantFuture
    )

    static func load(context: ModelContext, now: Date = .now) -> WidgetSnapshot {
        let engine = GoalEngine()
        guard let prefs = try? context.fetch(FetchDescriptor<Preferences>()).first else {
            return WidgetSnapshot(isTrainingDay: false, items: [], streak: 0, nextRefresh: now.addingTimeInterval(3600))
        }
        let today = engine.logicalDay(for: now, dayEndsHour: prefs.dayEndsHour)
        let entries = (try? context.fetch(FetchDescriptor<LogEntry>())) ?? []
        let daysWithEntries = Set(entries.map { engine.startOfDay($0.day) })
        let res = engine.resolve(today: today, nextTrainingDate: prefs.nextTrainingDate) { daysWithEntries.contains($0) }

        let totals = engine.totals(of: entries.filter { engine.startOfDay($0.day) == today }.map(\.record))
        let exercises = ((try? context.fetch(FetchDescriptor<Exercise>(sortBy: [SortDescriptor(\.order)]))) ?? [])
            .filter(\.isActive)
        let days = (try? context.fetch(FetchDescriptor<TrainingDay>())) ?? []
        let targets = days.first(where: { engine.startOfDay($0.date) == today && $0.kind == .training })?.targets
            ?? engine.targets(for: today, programStart: prefs.programStartDate, rampEnabled: prefs.rampEnabled,
                              exercises: exercises.map { ($0.key, $0.target) })
        let items = exercises.compactMap { e -> Item? in
            guard let t = targets[e.key], t > 0 else { return nil }
            return Item(id: e.key, name: e.name, total: totals[e.key, default: 0], target: t)
        }
        let streak = (try? context.fetch(FetchDescriptor<PlayerProgress>()).first?.streak) ?? 0
        return WidgetSnapshot(
            isTrainingDay: res.isTrainingDay,
            items: items,
            streak: streak,
            nextRefresh: engine.dayEnd(for: today, dayEndsHour: prefs.dayEndsHour)
        )
    }
}
