import SwiftUI

struct TodayView: View {
    @Environment(TrainingStore.self) private var store
    @State private var active: Exercise?
    @State private var showXP = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    header
                    if store.exercises.isEmpty {
                        emptyCard
                    } else if store.isTrainingDay {
                        ForEach(store.todayExercises) { ex in
                            ExerciseTile(exercise: ex) { active = ex }
                        }
                        statusLine
                    } else {
                        restCard
                        if store.prefs.activitiesEnabled { ActivitiesCard() }
                    }
                    let _ = store.revision
                    if let s = store.activeSuggestion, let ex = store.exercise(s.exercise) {
                        GoalSuggestionCard(suggestion: s, exercise: ex)
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showXP) { XPInfoView() }
            .sheet(item: $active) { ex in
                EntrySheet(exercise: ex)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(store.isTrainingDay ? "Training day" : "Rest day")
                    .font(.title2.bold())
                Text(store.today.dayLabel)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            HStack(spacing: 14) {
                HStack(spacing: 3) {
                    Image(systemName: "flame.fill").foregroundStyle(.orange)
                    Text("\(store.progress.streak)").font(.headline.monospacedDigit())
                    if store.prefs.freezesBanked > 0 {
                        Text(String(repeating: "❄️", count: store.prefs.freezesBanked)).font(.caption2)
                    }
                }
                Button { showXP = true } label: {
                    VStack(spacing: 3) {
                        Text("Lv \(store.progress.level)")
                            .font(.caption.bold())
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Capsule().fill(Color.accentColor.opacity(0.25)))
                        ProgressView(value: Double(store.progress.xpIntoLevel), total: Double(max(1, store.progress.xpForNextLevel)))
                            .frame(width: 44)
                            .tint(.accentColor)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Level \(store.progress.level). How XP works")
            }
        }
        .padding(.top, 8)
    }

    private var statusLine: some View {
        let text: String
        var color: Color = .secondary
        let totals = store.todayTotals
        let targets = store.todayTargets
        if let cleared = store.todayRecord?.clearedAt, store.todayRecord?.status == .cleared {
            text = "All done at \(cleared.shortTime)"
            color = Theme.done
        } else if !store.prefs.paceEnabled {
            let left = store.todayExercises.reduce(0) { $0 + max(0, targets[$1.key, default: 0] - totals[$1.key, default: 0]) }
            text = left > 0 ? "\(left) reps to go today" : ""
        } else {
            let expected = store.paceExpected
            var behind: (name: String, gap: Int)?
            var worst = 0.0
            for ex in store.todayExercises {
                let gap = expected[ex.key, default: 0] - totals[ex.key, default: 0]
                guard gap > 0 else { continue }
                let share = Double(gap) / Double(max(1, targets[ex.key, default: 1]))
                if share > worst {
                    worst = share
                    behind = (ex.name, gap)
                }
            }
            if let b = behind {
                text = "Behind pace — \(b.gap) \(b.name.lowercased()) to catch up"
                color = .orange
            } else if store.paceFraction <= 0 {
                text = "Pace starts at \(formatMinutes(store.prefs.paceStartMinutes))"
            } else {
                text = "On pace"
                color = Theme.done
            }
        }
        return VStack(spacing: 4) {
            Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(color)
            if store.freezeUsedOnPreviousDay {
                Text("Freeze used ❄️ — streak kept").font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }

    private var restCard: some View {
        VStack(spacing: 14) {
            Image(systemName: "moon.zzz.fill")
                .font(.system(size: 44))
                .foregroundStyle(.indigo)
            Text("Rest day — training tomorrow")
                .font(.title3.bold())
            if let prev = store.previousTrainingDay {
                VStack(spacing: 4) {
                    Text("Last training day · \(prev.date.dayLabel)").font(.caption).foregroundStyle(.secondary)
                    let totals = store.lastResult.days[store.engine.startOfDay(prev.date)]?.totals ?? [:]
                    let targets = prev.targets
                    Text(store.allExercises.filter { targets[$0.key] != nil }
                        .map { "\(totals[$0.key, default: 0])/\(targets[$0.key, default: 0])" }
                        .joined(separator: " · "))
                        .font(.headline.monospacedDigit())
                    Text(statusLabel(prev.status)).font(.caption.bold())
                        .foregroundStyle(prev.status == .cleared ? Theme.done : .secondary)
                }
            }
            Button("Train anyway") { store.makeTodayTraining() }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
        .background(RoundedRectangle(cornerRadius: 22).fill(Theme.tile))
        .padding(.top, 20)
    }

    private var emptyCard: some View {
        VStack(spacing: 14) {
            Image(systemName: "plus.circle.dashed").font(.system(size: 44)).foregroundStyle(Color.accentColor)
            Text("No exercises yet").font(.title3.bold())
            Text("Add exercises and daily targets in Settings.").foregroundStyle(.secondary)
            Button("Open Settings") { store.selectedTab = .settings }
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
        .background(RoundedRectangle(cornerRadius: 22).fill(Theme.tile))
        .padding(.top, 20)
    }
}

struct ExerciseTile: View {
    @Environment(TrainingStore.self) private var store
    let exercise: Exercise
    let onTap: () -> Void

    var body: some View {
        let total = store.todayTotals[exercise.key, default: 0]
        let target = store.todayTargets[exercise.key, default: 0]
        let done = total >= target
        let color = done ? Theme.done : exercise.color
        let entries = store.entries(for: exercise.key)

        Button(action: onTap) {
            HStack(spacing: 16) {
                ZStack {
                    ProgressRing(progress: Double(total) / Double(max(1, target)),
                                 pace: done || !store.prefs.paceEnabled ? nil : store.paceFraction,
                                 color: color, lineWidth: 11)
                    VStack(spacing: -2) {
                        Text("\(total)")
                            .font(.system(size: 30, weight: .bold, design: .rounded).monospacedDigit())
                            .contentTransition(.numericText(value: Double(total)))
                            .animation(.snappy, value: total)
                            .minimumScaleFactor(0.6)
                        Text("/\(target)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 12)
                }
                .frame(width: 96, height: 96)

                VStack(alignment: .leading, spacing: 5) {
                    Text(exercise.name).font(.title3.bold()).lineLimit(1)
                    if done {
                        let extra = total - target
                        Text(extra > 0 ? "Done ✓  +\(extra) extra" : "Done ✓")
                            .font(.headline).foregroundStyle(Theme.done)
                    } else {
                        Text("\(target - total) left").font(.headline).foregroundStyle(exercise.color)
                    }
                    Text(entrySummary(entries))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
                Image(systemName: "plus.circle.fill")
                    .font(.title)
                    .foregroundStyle(color.opacity(0.9))
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 128)
            .background(RoundedRectangle(cornerRadius: 22).fill(Theme.tile))
            .contentShape(RoundedRectangle(cornerRadius: 22))
        }
        .buttonStyle(.plain)
    }

    private func entrySummary(_ entries: [LogEntry]) -> String {
        if entries.isEmpty { return "Tap to log reps" }
        let recent = entries.prefix(4).reversed().map { e -> String in
            "\(e.loggedAt.shortTime) \(e.reps >= 0 ? "+" : "−")\(abs(e.reps))"
        }
        var s = recent.joined(separator: " · ")
        if entries.count > 4 { s += "  +\(entries.count - 4) more" }
        return s
    }
}

/// "Getting easy?" — offers a one-tap raise when a goal looks too easy.
struct GoalSuggestionCard: View {
    @Environment(TrainingStore.self) private var store
    let suggestion: GoalSuggestion
    let exercise: Exercise

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Getting easy?", systemImage: "chart.line.uptrend.xyaxis")
                .font(.headline)
                .foregroundStyle(exercise.color)
            Text(reason).font(.subheadline)
            Text("Raise to \(suggestion.suggested) a day for \(GoalEngine.newGoalBonusPercent)% bonus XP on \(exercise.name.lowercased()) for \(GoalEngine.newGoalDays) days. Starts tomorrow.")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Button {
                    withAnimation { store.acceptSuggestion(suggestion) }
                } label: {
                    Text("Raise to \(suggestion.suggested)").bold().frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(exercise.color)
                Button("Not now") {
                    withAnimation { store.snoozeSuggestion(suggestion) }
                }
                .buttonStyle(.bordered)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20).fill(Theme.tile))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(exercise.color.opacity(0.5), lineWidth: 1))
    }

    private var reason: String {
        let name = exercise.name.lowercased()
        switch suggestion.reason {
        case .sameTarget(let days):
            return "You've hit \(suggestion.current) \(name) \(days) training days in a row."
        case .bigSets(let days):
            return "On \(days) of the last 14 days, one set covered most of your \(suggestion.current) \(name)."
        case .early(let days):
            return "You finished your \(name) before noon on \(days) of your last 14 training days."
        }
    }
}
