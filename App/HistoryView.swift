import Charts
import SwiftUI

struct HistoryView: View {
    @Environment(TrainingStore.self) private var store
    @State private var selectedDay: DaySelection?
    @State private var chartExercise: String?
    @State private var reordering = false
    @AppStorage("historyTileOrder") private var tileOrder = ""

    struct DaySelection: Identifiable {
        let date: Date
        var id: Date { date }
    }

    var body: some View {
        let _ = store.revision
        let days = store.allDays()
        let daysByDate = Dictionary(days.map { (store.engine.startOfDay($0.date), $0) }, uniquingKeysWith: { a, _ in a })

        let split = store.engine.historyDays(training: Set(days.filter { $0.kind == .training }.map(\.date)),
                                             active: Set(store.lastResult.activityPoints.keys), today: store.today)

        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    ForEach(HistoryTile.order(from: tileOrder)) { tile in
                        switch tile {
                        case .training:
                            card(tile.title, subtitle: "Last \(GoalEngine.historyWeeks) weeks") { trainingGrid(split.training, daysByDate) }
                        case .rest:
                            card(tile.title, subtitle: "Last \(GoalEngine.historyWeeks) weeks") { restGrid(split.rest) }
                        case .records: card(tile.title) { records }
                        case .totals: card(tile.title) { totalsChart(days) }
                        case .achievements: card(tile.title) { milestones }
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("History")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Reorder tiles", systemImage: "arrow.up.arrow.down") { reordering = true }
                }
            }
            .sheet(isPresented: $reordering) { TileOrderSheet(saved: $tileOrder).presentationDetents([.medium, .large]) }
            .sheet(item: $selectedDay) { sel in
                DayDetailView(date: sel.date, day: daysByDate[sel.date])
                    .presentationDetents([.medium, .large])
            }
        }
    }

    private func card<C: View>(_ title: String, subtitle: String? = nil, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline)
                Spacer()
                if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary) }
            }
            content()
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20).fill(Theme.tile))
    }

    // MARK: Training and rest days

    /// Squares in reading order: the oldest day top left, the newest last.
    private func dayGrid<C: View>(_ dates: [Date], @ViewBuilder cell: @escaping (Date) -> C) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 14), spacing: 4) {
            ForEach(dates, id: \.self) { cell($0) }
        }
    }

    @ViewBuilder
    private func trainingGrid(_ dates: [Date], _ daysByDate: [Date: TrainingDay]) -> some View {
        if dates.isEmpty {
            Text("Your training days will show here.").font(.subheadline).foregroundStyle(.secondary)
        } else {
            dayGrid(dates) { trainingCell($0, daysByDate[$0]) }
            HStack(spacing: 10) {
                legend(Color.secondary.opacity(0.15), "0")
                legend(Theme.done.opacity(0.3), "1–49%")
                legend(Theme.done.opacity(0.6), "50–99%")
                legend(Theme.done, "Cleared")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
    }

    private func trainingCell(_ date: Date, _ day: TrainingDay?) -> some View {
        let pct = GoalEngine.completion(totals: store.lastResult.days[date]?.totals ?? [:], targets: day?.targets ?? [:])
        let cleared = day?.status == .cleared
        let color: Color = cleared ? Theme.done
            : pct >= 0.5 ? Theme.done.opacity(0.6)
            : pct > 0 ? Theme.done.opacity(0.3)
            : Color.secondary.opacity(0.15)
        return Button { selectedDay = DaySelection(date: date) } label: {
            square(color, isToday: date == store.today)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(date.dayLabel), \(cleared ? "cleared" : "\(Int(pct * 100))%")")
    }

    @ViewBuilder
    private func restGrid(_ dates: [Date]) -> some View {
        if dates.isEmpty {
            Text("No rest days in the last \(GoalEngine.historyWeeks) weeks.").font(.subheadline).foregroundStyle(.secondary)
        } else {
            dayGrid(dates) { date in
                let active = store.lastResult.activityPoints[date] != nil
                square(active ? Theme.done.opacity(0.15) : Color.secondary.opacity(0.1), isToday: date == store.today)
                    .overlay {
                        if active {
                            Image(systemName: "leaf.fill").font(.system(size: 11)).foregroundStyle(Theme.done)
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(date.dayLabel), \(active ? "active rest" : "rest")")
            }
            HStack(spacing: 10) {
                legend(Color.secondary.opacity(0.15), "Rest")
                HStack(spacing: 4) {
                    Image(systemName: "leaf.fill").foregroundStyle(Theme.done)
                    Text("Active rest")
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
    }

    private func square(_ color: Color, isToday: Bool) -> some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(color)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if isToday { RoundedRectangle(cornerRadius: 4).stroke(Color.primary, lineWidth: 1.5) }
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
        return RecordsGrid(records: Friends.recordLines(store: store), daysCleared: p.daysCleared,
                           longestStreak: p.longestStreak, totalXP: p.totalXP, level: p.level)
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

/// Drag to reorder the tiles on History.
struct TileOrderSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var saved: String

    var body: some View {
        NavigationStack {
            List {
                ForEach(HistoryTile.order(from: saved)) { Text($0.title) }
                    .onMove { source, destination in
                        var order = HistoryTile.order(from: saved)
                        order.move(fromOffsets: source, toOffset: destination)
                        saved = HistoryTile.save(order)
                    }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Reorder tiles")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Reset") { saved = "" }.disabled(HistoryTile.order(from: saved) == HistoryTile.allCases)
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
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
