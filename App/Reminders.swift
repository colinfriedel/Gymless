import Foundation
import UserNotifications

enum Reminders {
    private struct Planned {
        let id: String
        let date: Date
        let title: String
        let body: String
    }

    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// Rebuilds every pending reminder from the current state.
    /// Today: what's left, skipping reminders that would find you on pace.
    /// Upcoming days: the next training day plus the following days, so a skipped (shifted) day still gets reminders.
    @MainActor
    static func reschedule(store: TrainingStore) {
        let p = store.prefs
        let engine = store.engine
        let now = Date.now
        var planned: [Planned] = []
        let hasGoal = !store.exercises.isEmpty

        if p.remindersEnabled && p.onboarded && hasGoal {
            let today = store.today
            let times = p.reminderMinutes.sorted()

            if store.isTrainingDay {
                let targets = store.todayTargets
                let totals = store.todayTotals
                if !GoalEngine.isCleared(totals: totals, targets: targets) {
                    let left = leftText(totals: totals, targets: targets, store: store)
                    for (i, minutes) in times.enumerated() {
                        let fire = engine.time(minutes, on: today)
                        guard fire > now else { continue }
                        if p.paceEnabled && p.skipRemindersWhenOnPace {
                            let f = engine.paceFraction(at: fire, day: today, startMinutes: p.paceStartMinutes,
                                                        endMinutes: p.lastCallMinutes)
                            let expected = engine.expected(targets: targets, fraction: f)
                            if totals.total > 0 && engine.isOnPace(totals: totals, expected: expected) { continue }
                        }
                        planned.append(Planned(id: id(today, i), date: fire, title: "Training time 💪", body: left))
                    }
                    let last = engine.time(p.lastCallMinutes, on: today)
                    if last > now {
                        planned.append(Planned(id: id(today, 99), date: last, title: "Last call for today", body: left))
                    }
                }
            } else if p.restDayNote {
                let fire = engine.time(600, on: today)
                if fire > now {
                    planned.append(Planned(id: id(today, 50), date: fire, title: "Gymless", body: "Rest day. Training tomorrow."))
                }
            }

            let start = engine.upcomingTrainingStart(today: today, isTrainingDay: store.isTrainingDay,
                                                     todayHasEntries: !store.todayEntries.isEmpty,
                                                     nextTrainingDate: p.nextTrainingDate)
            if p.restDayNote {
                var d = engine.addDays(1, to: today)
                while d < start {
                    planned.append(Planned(id: id(d, 50), date: engine.time(600, on: d), title: "Gymless", body: "Rest day. Training tomorrow."))
                    d = engine.addDays(1, to: d)
                }
            }
            for offset in 0..<6 {
                let day = engine.addDays(offset, to: start)
                let left = leftText(totals: [:], targets: store.currentTargets(for: day), store: store)
                for (i, minutes) in times.enumerated() {
                    planned.append(Planned(id: id(day, i), date: engine.time(minutes, on: day), title: "Training time 💪", body: left))
                }
                planned.append(Planned(id: id(day, 99), date: engine.time(p.lastCallMinutes, on: day),
                                       title: "Last call for today", body: left))
            }
        }

        let calendar = engine.calendar
        let requests = planned.filter { $0.date > now }.prefix(60).map { p -> UNNotificationRequest in
            let content = UNMutableNotificationContent()
            content.title = p.title
            content.body = p.body
            content.sound = .default
            let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: p.date)
            return UNNotificationRequest(identifier: p.id, content: content,
                                         trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
        }

        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        for r in requests { center.add(r) }
    }

    @MainActor
    static func leftText(totals: Counts, targets: Counts, store: TrainingStore) -> String {
        let parts = store.exercises.compactMap { ex -> String? in
            let left = targets[ex.key, default: 0] - totals[ex.key, default: 0]
            return left > 0 ? "\(left) \(ex.name.lowercased())" : nil
        }
        return parts.isEmpty ? "All done for today!" : parts.joined(separator: " · ") + " to go"
    }

    private static func id(_ day: Date, _ index: Int) -> String {
        "stayfit-\(Int(day.timeIntervalSince1970))-\(index)"
    }
}
