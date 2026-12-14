import Foundation
import SwiftData

/// Everything needed to rebuild the app's state. Stats are not exported: they are recomputed on import.
struct Backup: Codable {
    struct PrefsDTO: Codable {
        var programStartDate: Date
        var nextTrainingDate: Date
        var dayEndsHour: Int
        var rampEnabled: Bool
        var reminderMinutes: [Int]
        var lastCallMinutes: Int
        var remindersEnabled: Bool
        var skipRemindersWhenOnPace: Bool
        var paceEnabled: Bool?
        // Added in 1.1 (8); optional so older backups still import.
        var rampStartPercent: Int?
        var rampWeeks: Int?
        var progressionEnabled: Bool?
        var progressionPercent: Int?
        var progressionWeeks: Int?
        var lastProgressionDate: Date?
        var suggestRaises: Bool?
        var activitiesEnabled: Bool?
        var restDayNote: Bool
    }

    struct ExerciseDTO: Codable {
        var id: UUID
        var name: String
        var target: Int
        var alternates: [String]
        var order: Int
        var colorIndex: Int
        var symbol: String
        var isActive: Bool
    }

    struct DayDTO: Codable {
        var date: Date
        var kind: String
        var targets: Counts
        var rampPercent: Int
    }

    struct ActivityDTO: Codable {
        var day: Date
        var kind: String
        var amount: Double
        var loggedAt: Date
    }

    struct GoalChangeDTO: Codable {
        var exerciseID: String
        var day: Date
        var oldTarget: Int
        var newTarget: Int
        var automatic: Bool
    }

    struct EntryDTO: Codable {
        var id: UUID
        var day: Date
        var exerciseID: String
        var movement: String
        var reps: Int
        var loggedAt: Date
        var kind: String
    }

    var version = 2
    var exportedAt: Date
    var prefs: PrefsDTO
    var exercises: [ExerciseDTO]
    var days: [DayDTO]
    var entries: [EntryDTO]
    var goalChanges: [GoalChangeDTO]?
    var activities: [ActivityDTO]?

    @MainActor
    init(store: TrainingStore) {
        let p = store.prefs
        exportedAt = .now
        prefs = PrefsDTO(programStartDate: p.programStartDate, nextTrainingDate: p.nextTrainingDate,
                         dayEndsHour: p.dayEndsHour, rampEnabled: p.rampEnabled,
                         reminderMinutes: p.reminderMinutes, lastCallMinutes: p.lastCallMinutes,
                         remindersEnabled: p.remindersEnabled, skipRemindersWhenOnPace: p.skipRemindersWhenOnPace,
                         paceEnabled: p.paceEnabled,
                         rampStartPercent: p.rampStartPercent, rampWeeks: p.rampWeeks,
                         progressionEnabled: p.progressionEnabled, progressionPercent: p.progressionPercent,
                         progressionWeeks: p.progressionWeeks, lastProgressionDate: p.lastProgressionDate,
                         suggestRaises: p.suggestRaises, activitiesEnabled: p.activitiesEnabled, restDayNote: p.restDayNote)
        exercises = store.allExercises.map {
            ExerciseDTO(id: $0.id, name: $0.name, target: $0.target, alternates: $0.alternates, order: $0.order,
                        colorIndex: $0.colorIndex, symbol: $0.symbol, isActive: $0.isActive)
        }
        days = store.allDays().map { DayDTO(date: $0.date, kind: $0.kindRaw, targets: $0.targets, rampPercent: $0.rampPercent) }
        entries = store.allEntries().map {
            EntryDTO(id: $0.id, day: $0.day, exerciseID: $0.exerciseID, movement: $0.movement,
                     reps: $0.reps, loggedAt: $0.loggedAt, kind: $0.kindRaw)
        }
        activities = store.allActivities().map {
            ActivityDTO(day: $0.day, kind: $0.kindRaw, amount: $0.amount, loggedAt: $0.loggedAt)
        }
        goalChanges = store.goalChanges().map {
            GoalChangeDTO(exerciseID: $0.exerciseID, day: $0.day, oldTarget: $0.oldTarget, newTarget: $0.newTarget,
                          automatic: $0.automatic)
        }
    }

    func apply(to p: Preferences, context: ModelContext) {
        p.programStartDate = prefs.programStartDate
        p.nextTrainingDate = prefs.nextTrainingDate
        p.dayEndsHour = prefs.dayEndsHour
        p.rampEnabled = prefs.rampEnabled
        p.reminderMinutes = prefs.reminderMinutes
        p.lastCallMinutes = prefs.lastCallMinutes
        p.remindersEnabled = prefs.remindersEnabled
        p.skipRemindersWhenOnPace = prefs.skipRemindersWhenOnPace
        p.paceEnabled = prefs.paceEnabled ?? true
        p.rampStartPercent = prefs.rampStartPercent ?? GoalEngine.defaultRampStart
        p.rampWeeks = prefs.rampWeeks ?? GoalEngine.defaultRampWeeks
        p.progressionEnabled = prefs.progressionEnabled ?? false
        p.progressionPercent = prefs.progressionPercent ?? 5
        p.progressionWeeks = prefs.progressionWeeks ?? 2
        p.lastProgressionDate = prefs.lastProgressionDate
        p.suggestRaises = prefs.suggestRaises ?? true
        p.activitiesEnabled = prefs.activitiesEnabled ?? true
        p.restDayNote = prefs.restDayNote
        p.onboarded = true
        for e in exercises {
            let ex = Exercise(id: e.id, name: e.name, target: e.target, order: e.order, colorIndex: e.colorIndex,
                              symbol: e.symbol, alternates: e.alternates)
            ex.isActive = e.isActive
            context.insert(ex)
        }
        for d in days {
            context.insert(TrainingDay(date: d.date, kind: DayKind(rawValue: d.kind) ?? .training,
                                       targets: d.targets, rampPercent: d.rampPercent))
        }
        for a in activities ?? [] {
            if let kind = ActivityKind(rawValue: a.kind) {
                context.insert(ActivityLog(day: a.day, kind: kind, amount: a.amount, loggedAt: a.loggedAt))
            }
        }
        for g in goalChanges ?? [] {
            context.insert(GoalChange(exerciseID: g.exerciseID, day: g.day, oldTarget: g.oldTarget, newTarget: g.newTarget,
                                      automatic: g.automatic))
        }
        for e in entries {
            context.insert(LogEntry(id: e.id, day: e.day, exerciseID: e.exerciseID, movement: e.movement,
                                    reps: e.reps, loggedAt: e.loggedAt, kind: EntryKind(rawValue: e.kind) ?? .add))
        }
    }

    static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }

    static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}
