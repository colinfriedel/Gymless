import Charts
import SwiftUI

struct HistoryView: View {
    @Environment(TrainingStore.self) private var store
    @State private var selectedDay: DaySelection?
    @State private var chartExercise: String?

    struct DaySelection: Identifiable {
        let date: Date
        var id: Date { date }
    }

    var body: some View {
        let _ = store.revision
        let days = store.allDays()
        let daysByDate = Dictionary(days.map { (store.engine.startOfDay($0.date), $0) }, uniquingKeysWith: { a, _ in a })

        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    card("Last 16 weeks") { heatmap(daysByDate) }
                    card("Daily totals") { totalsChart(days) }
                    card("Records") { records }
                    card("Achievements") { milestones }
                }
                .padding()
            }
            .navigationTitle("History")
            .sheet(item: $selectedDay) { sel in
                DayDetailView(date: sel.date, day: daysByDate[sel.date])
                    .presentationDetents([.medium, .large])
            }
        }
    }

    private func card<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            content()
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20).fill(Theme.tile))
    }

    // MARK: Heatmap

    private func heatmap(_ daysByDate: [Date: TrainingDay]) -> some View {
        let engine = store.engine
        let cal = engine.calendar
        let today = store.today
        let weekday = cal.component(.weekday, from: today) - cal.firstWeekday
        let thisWeekStart = engine.addDays(-((weekday + 7) % 7), to: today)
        let start = engine.addDays(-7 * 15, to: thisWeekStart)
        let programStart = engine.startOfDay(store.prefs.programStartDate)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 3) {
                ForEach(0..<16, id: \.self) { week in
                    VStack(spacing: 3) {
                        ForEach(0..<7, id: \.self) { dow in
                            let date = engine.addDays(week * 7 + dow, to: start)
                            cell(date: date, day: daysByDate[date], today: today, programStart: programStart)
                        }
                    }
                }
            }
            HStack(spacing: 10) {
                legend(Color.secondary.opacity(0.15), "0")
                legend(Theme.done.opacity(0.3), "1–49%")
                legend(Theme.done.opacity(0.6), "50–99%")
                legend(Theme.done, "Cleared")
                HStack(spacing: 4) {
                    Image(systemName: "leaf.fill").foregroundStyle(Theme.done)
                    Text("Active rest")
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func cell(date: Date, day: TrainingDay?, today: Date, programStart: Date) -> some View {
        let size: CGFloat = 17
        if date > today {
            Color.clear.frame(width: size, height: size)
        } else if let day, day.kind == .training {
            let result = store.lastResult.days[date]
            let pct = GoalEngine.completion(totals: result?.totals ?? [:], targets: day.targets)
            let color: Color = day.status == .cleared ? Theme.done
                : pct >= 0.5 ? Theme.done.opacity(0.6)
                : pct > 0 ? Theme.done.opacity(0.3)
                : Color.secondary.opacity(0.15)
            RoundedRectangle(cornerRadius: 4)
                .fill(color)
                .frame(width: size, height: size)
                .overlay {
                    if date == today { RoundedRectangle(cornerRadius: 4).stroke(Color.primary, lineWidth: 1.5) }
                }
                .onTapGesture { selectedDay = DaySelection(date: date) }
        } else {
            RoundedRectangle(cornerRadius: 4)
                .fill(Color.secondary.opacity(0.07))
                .frame(width: size, height: size)
                .overlay {
                    if store.lastResult.activityPoints[date] != nil {
                        // Rest day with an activity.
                        Image(systemName: "leaf.fill").font(.system(size: 8)).foregroundStyle(Theme.done)
                    } else if date >= programStart {
                        Circle().fill(Color.secondary.opacity(0.35)).frame(width: 4, height: 4)
                    }
                }
        }
    }

    private func legend(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 10, height: 10)
            Text(label)
        }
    }

    // MARK: Chart

    @ViewBuilder
    private func totalsChart(_ days: [TrainingDay]) -> some View {
        let exercises = store.exercises
        let selected = exercises.first { $0.key == chartExercise } ?? exercises.first
        if let ex = selected {
            let recent = days.filter { $0.kind == .training && $0.targets[ex.key] != nil }.suffix(30)
            let points = recent.map { day -> (label: String, total: Int, target: Int) in
                let r = store.lastResult.days[store.engine.startOfDay(day.date)]
                return (day.date.formatted(.dateTime.month(.defaultDigits).day()),
                        r?.totals[ex.key, default: 0] ?? 0, day.targets[ex.key, default: 0])
            }
            VStack(spacing: 10) {
                Picker("Exercise", selection: Binding(get: { ex.key }, set: { chartExercise = $0 })) {
                    ForEach(exercises) { Text($0.name).tag($0.key) }
                }
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .leading)
                if points.isEmpty {
                    Text("Log a training day to see your totals here.")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 120)
                } else {
                    Chart {
                        ForEach(points, id: \.label) { p in
                            BarMark(x: .value("Day", p.label), y: .value("Reps", p.total), width: .ratio(0.7))
                                .foregroundStyle(p.total >= p.target ? Theme.done : ex.color)
                                .cornerRadius(3)
                            RectangleMark(x: .value("Day", p.label), y: .value("Target", p.target), height: 2)
                                .foregroundStyle(Color.primary.opacity(0.7))
                        }
                    }
                    .chartXAxis {
                        AxisMarks { _ in AxisValueLabel(collisionResolution: .greedy) }
                    }
                    .frame(height: 180)
                }
            }
        } else {
            Text("Add an exercise in Settings to get started.").foregroundStyle(.secondary)
        }
    }

    // MARK: Records

    private var records: some View {
        let p = store.progress
        let lifetime = p.lifetime
        let best = p.bestEntry
        let shown = store.allExercises.filter { $0.isActive || lifetime[$0.key, default: 0] > 0 }
        return Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
            GridRow {
                Text("")
                Text("Lifetime").font(.caption).foregroundStyle(.secondary)
                Text("Best set").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(shown) { ex in
                GridRow {
                    Label(ex.name, systemImage: ex.symbol).foregroundStyle(ex.color).lineLimit(1)
                    Text(lifetime[ex.key, default: 0].formatted()).monospacedDigit()
                    Text("\(best[ex.key, default: 0])").monospacedDigit()
                }
            }
            Divider().gridCellUnsizedAxes(.horizontal)
            GridRow { Text("Days cleared"); Text("\(p.daysCleared)").monospacedDigit(); Text("") }
            GridRow { Text("Longest streak"); Text("\(p.longestStreak)").monospacedDigit(); Text("") }
            GridRow { Text("Total XP"); Text(p.totalXP.formatted()).monospacedDigit(); Text("Lv \(p.level)") }
        }
        .font(.subheadline)
    }

    // MARK: Achievements

    private var milestones: some View {
        let unlocked = Set(store.progress.unlockedMilestones)
        let all = store.milestones
        return VStack(alignment: .leading, spacing: 10) {
            Text("\(all.filter { unlocked.contains($0.id) }.count) of \(all.count) earned · 50 XP each")
                .font(.caption)
                .foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 10)], spacing: 10) {
                ForEach(all) { m in
                    let on = unlocked.contains(m.id)
                    VStack(spacing: 6) {
                        Image(systemName: m.symbol)
                            .font(.title2)
                            .foregroundStyle(on ? Color.yellow : Color.secondary.opacity(0.4))
                        Text(m.title)
                            .font(.caption2)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(on ? .primary : .secondary)
                            .lineLimit(3, reservesSpace: true)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .padding(.horizontal, 4)
                    .background(RoundedRectangle(cornerRadius: 14).fill(on ? Color.yellow.opacity(0.12) : Color.secondary.opacity(0.06)))
                    .opacity(on ? 1 : 0.6)
                }
            }
        }
    }
}

struct DayDetailView: View {
    @Environment(TrainingStore.self) private var store
    let date: Date
    let day: TrainingDay?

    var body: some View {
        let entries = store.entries(on: date)
        let result = store.lastResult.days[store.engine.startOfDay(date)]
        NavigationStack {
            List {
                if let day {
                    Section {
                        HStack { Text("Status"); Spacer(); Text(statusLabel(day.status)).bold() }
                        if let c = day.clearedAt {
                            HStack { Text("Cleared at"); Spacer(); Text(c.shortTime) }
                        }
                        HStack { Text("XP earned"); Spacer(); Text("\(day.xpEarned)") }
                        if result?.freezeUsed == true { Text("Freeze used ❄️") }
                    }
                    Section("Totals") {
                        let targets = day.targets
                        ForEach(store.allExercises.filter { targets[$0.key] != nil }) { ex in
                            HStack {
                                Label(ex.name, systemImage: ex.symbol).foregroundStyle(ex.color)
                                Spacer()
                                Text("\(result?.totals[ex.key, default: 0] ?? 0) / \(targets[ex.key, default: 0])").monospacedDigit()
                            }
                        }
                    }
                }
                Section("Entries") {
                    if entries.isEmpty { Text("No entries").foregroundStyle(.secondary) }
                    ForEach(entries) { e in
                        HStack {
                            Text(e.loggedAt.shortTime).foregroundStyle(.secondary).monospacedDigit()
                            Text(e.kind == .correction ? "\(e.movement) (set total)" : e.movement)
                            Spacer()
                            Text(e.reps >= 0 ? "+\(e.reps)" : "−\(abs(e.reps))").bold().monospacedDigit()
                        }
                    }
                }
            }
            .navigationTitle(date.dayLabel)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
