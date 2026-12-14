import Foundation
import SwiftData

// The first version of the app ("Day Board") stored three fixed exercise slots.
// These classes mirror that schema exactly so its store can be read once and converted.

@Model final class AppSettings {
    var programStartDate: Date
    var nextBoardDate: Date
    var dayEndsHour: Int = 3
    var rampEnabled: Bool = true
    var reminderMinutes: [Int] = [600, 780, 960, 1140]
    var lastCallMinutes: Int = 1230
    var remindersEnabled: Bool = true
    var skipRemindersWhenOnPace: Bool = true
    var restDayNote: Bool = false
    var freezesBanked: Int = 0
    var lastFreezeAwardDate: Date?
    var onboarded: Bool = false
    init() { programStartDate = .now; nextBoardDate = .now }
}

@Model final class SlotConfig {
    @Attribute(.unique) var slot: String
    var displayName: String
    var manualTarget: Int?
    var alternates: [String]
    init() { slot = ""; displayName = ""; alternates = [] }
}

@Model final class BoardDay {
    @Attribute(.unique) var date: Date
    var kindRaw: String
    var targetPull: Int
    var targetPush: Int
    var targetCore: Int
    var statusRaw: String
    var clearedAt: Date?
    var xpEarned: Int = 0
    init() { date = .now; kindRaw = ""; targetPull = 0; targetPush = 0; targetCore = 0; statusRaw = "" }
}

@Model final class BoardEntry {
    @Attribute(.unique) var id: UUID
    var boardDate: Date
    var slot: String
    var movement: String
    var reps: Int
    var loggedAt: Date
    var kindRaw: String
    init() { id = UUID(); boardDate = .now; slot = ""; movement = ""; reps = 0; loggedAt = .now; kindRaw = "" }
}

@Model final class PlayerStats {
    var totalXP: Int = 0
    var level: Int = 1
    var boardStreak: Int = 0
    var longestBoardStreak: Int = 0
    var lifetimePull: Int = 0
    var lifetimePush: Int = 0
    var lifetimeCore: Int = 0
    var bestEntryPull: Int = 0
    var bestEntryPush: Int = 0
    var bestEntryCore: Int = 0
    var boardsCleared: Int = 0
    var unlockedMilestones: [String] = []
    var xpIntoLevel: Int = 0
    var xpForNextLevel: Int = 300
    init() {}
}

enum LegacyMigration {
    private static let schema = Schema([AppSettings.self, SlotConfig.self, BoardDay.self, BoardEntry.self, PlayerStats.self])

    private static var storeURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppGroup.id)?
            .appendingPathComponent("Library/Application Support/DayBoard.store")
    }

    /// Converts a "Day Board" store into the current one, then deletes it. Safe to call on every launch.
    @MainActor
    static func runIfNeeded(into context: ModelContext) {
        guard let url = storeURL, FileManager.default.fileExists(atPath: url.path) else { return }
        let config = ModelConfiguration("DayBoard", schema: schema, groupContainer: .identifier(AppGroup.id), cloudKitDatabase: .none)
        guard let legacy = try? ModelContainer(for: schema, configurations: [config]) else { return }
        let old = ModelContext(legacy)
        guard let settings = try? old.fetch(FetchDescriptor<AppSettings>()).first else {
            removeStore(at: url)
            return
        }
        let slots = (try? old.fetch(FetchDescriptor<SlotConfig>())) ?? []
        let days = (try? old.fetch(FetchDescriptor<BoardDay>())) ?? []
        let entries = (try? old.fetch(FetchDescriptor<BoardEntry>())) ?? []

        // Start from a clean slate in the new store.
        for e in (try? context.fetch(FetchDescriptor<Exercise>())) ?? [] { context.delete(e) }
        for p in (try? context.fetch(FetchDescriptor<Preferences>())) ?? [] { context.delete(p) }

        let defaults: [(slot: String, name: String, target: Int, symbol: String, alternates: [String])] = [
            ("pull", "Pullups", 100, "figure.climbing", ["Chin-ups"]),
            ("push", "Pushups", 200, "figure.strengthtraining.functional", ["Incline pushups", "Diamond pushups"]),
            ("core", "Situps", 100, "figure.core.training", ["Crunches", "Leg raises", "Hanging knee raises"]),
        ]
        var idForSlot: [String: String] = [:]
        for (i, d) in defaults.enumerated() {
            let cfg = slots.first { $0.slot == d.slot }
            // The old app pre-filled alternates; keep only ones the user added.
            let custom = (cfg?.alternates ?? []).filter { !d.alternates.contains($0) }
            let ex = Exercise(name: cfg?.displayName ?? d.name, target: cfg?.manualTarget ?? d.target,
                              order: i, colorIndex: i, symbol: d.symbol, alternates: custom)
            context.insert(ex)
            idForSlot[d.slot] = ex.key
        }

        let prefs = Preferences(today: settings.programStartDate)
        prefs.programStartDate = settings.programStartDate
        prefs.nextTrainingDate = settings.nextBoardDate
        prefs.dayEndsHour = settings.dayEndsHour
        prefs.rampEnabled = settings.rampEnabled
        prefs.reminderMinutes = settings.reminderMinutes
        prefs.lastCallMinutes = settings.lastCallMinutes
        prefs.remindersEnabled = settings.remindersEnabled
        prefs.skipRemindersWhenOnPace = settings.skipRemindersWhenOnPace
        prefs.restDayNote = settings.restDayNote
        prefs.onboarded = settings.onboarded
        context.insert(prefs)

        let engine = GoalEngine()
        for d in days {
            var targets: Counts = [:]
            if let id = idForSlot["pull"] { targets[id] = d.targetPull }
            if let id = idForSlot["push"] { targets[id] = d.targetPush }
            if let id = idForSlot["core"] { targets[id] = d.targetCore }
            let pct = engine.rampPercent(programStart: settings.programStartDate, date: d.date, rampEnabled: settings.rampEnabled)
            let day = TrainingDay(date: d.date, kind: d.kindRaw == "rest" ? .rest : .training, targets: targets, rampPercent: pct)
            context.insert(day)
        }
        for e in entries {
            guard let id = idForSlot[e.slot] else { continue }
            context.insert(LogEntry(id: e.id, day: e.boardDate, exerciseID: id, movement: e.movement,
                                    reps: e.reps, loggedAt: e.loggedAt, kind: EntryKind(rawValue: e.kindRaw) ?? .add))
        }
        do {
            try context.save()
            removeStore(at: url)
        } catch {
            context.rollback()
        }
    }

    private static func removeStore(at url: URL) {
        for suffix in ["", "-shm", "-wal"] {
            try? FileManager.default.removeItem(at: URL(fileURLWithPath: url.path + suffix))
        }
    }
}
