import SwiftUI

/// Units for rest-day activities. Amounts are stored in miles and yards; metric phones see km and meters.
enum ActivityFormat {
    static var metric: Bool { Locale.current.measurementSystem == .metric }

    static let kmPerMile = 1.609344
    static let metersPerYard = 0.9144

    /// Display-unit value → stored value.
    static func stored(_ value: Double, _ kind: ActivityKind) -> Double {
        guard metric else { return value }
        switch kind.unit {
        case .miles: return value / kmPerMile
        case .yards: return value / metersPerYard
        case .minutes, .pages: return value
        }
    }

    /// Stored value → display-unit value.
    static func display(_ value: Double, _ kind: ActivityKind) -> Double {
        guard metric else { return value }
        switch kind.unit {
        case .miles: return value * kmPerMile
        case .yards: return value * metersPerYard
        case .minutes, .pages: return value
        }
    }

    static func unitLabel(_ kind: ActivityKind, plural: Bool = true) -> String {
        switch kind.unit {
        case .miles: return metric ? "km" : "mi"
        case .yards: return metric ? "m" : "yd"
        case .minutes: return "min"
        case .pages: return plural ? "pages" : "page"
        }
    }

    static func number(_ v: Double) -> String {
        v.formatted(.number.precision(.fractionLength(0...1)))
    }

    /// "3 mi", "1,000 yd", "20 min", "1 page".
    static func amount(_ stored: Double, _ kind: ActivityKind, short: Bool = false) -> String {
        let v = display(stored, kind)
        return "\(number(v)) \(unitLabel(kind, plural: v != 1))"
    }

    /// How much earns one point, in display units: "1 mi", "400 yd", "10 min".
    static func perPoint(_ kind: ActivityKind) -> String {
        amount(kind.perPoint, kind)
    }

    /// Quick picks, in display units.
    static func quickPicks(_ kind: ActivityKind) -> [Double] {
        switch kind {
        case .run, .hike, .walk: return metric ? [2, 3, 5, 10] : [1, 2, 3, 5]
        case .bike: return metric ? [10, 20, 30, 40] : [5, 10, 15, 20]
        case .swim: return [500, 1000, 1500, 2000]
        case .meditate: return [5, 10, 15, 20]
        case .read: return [15, 20, 30, 60]
        case .journal: return [1, 2, 3]
        }
    }
}

/// Rest-day card: optional activities for extra XP.
struct ActivitiesCard: View {
    @Environment(TrainingStore.self) private var store
    @State private var active: ActivityKind?

    var body: some View {
        let _ = store.revision
        let amounts = store.todayActivityAmounts
        let pointXP = store.activityPointXP
        let earned = GoalEngine.activityXP(points: store.todayActivityPoints, pointXP: pointXP)
        let cap = GoalEngine.activityXP(points: GoalEngine.maxPointsPerDay, pointXP: pointXP)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Extra XP", systemImage: "leaf.fill").font(.headline).foregroundStyle(Theme.done)
                Spacer()
                Text("\(earned) / \(cap) XP").font(.subheadline.monospacedDigit().bold())
                    .foregroundStyle(earned > 0 ? Theme.done : .secondary)
            }
            Text("Optional. Doesn't count toward any goal, just bonus XP for staying active.")
                .font(.caption).foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(ActivityKind.allCases) { kind in
                    let done = amounts[kind]
                    Button { active = kind } label: {
                        VStack(spacing: 4) {
                            Image(systemName: kind.symbol).font(.title3)
                            Text(kind.name).font(.caption.bold())
                            Text(done.map { ActivityFormat.amount($0, kind) } ?? "+\(pointXP)/\(ActivityFormat.perPoint(kind))")
                                .font(.system(size: 10).monospacedDigit())
                                .lineLimit(1).minimumScaleFactor(0.7)
                                .foregroundStyle(done == nil ? .secondary : Theme.done)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 12)
                            .fill(done == nil ? Color.secondary.opacity(0.12) : Theme.done.opacity(0.22)))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 20).fill(Theme.tile))
        .sheet(item: $active) { kind in
            ActivitySheet(kind: kind).presentationDetents([.medium, .large])
        }
    }
}

struct ActivitySheet: View {
    @Environment(TrainingStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let kind: ActivityKind
    @State private var text = ""
    @FocusState private var focused: Bool

    /// Extra XP this entry would add today, after the caps.
    private func xpGain(amounts: [ActivityKind: Double], pointXP: Int) -> Int {
        var after = amounts
        after[kind, default: 0] += ActivityFormat.stored(value, kind)
        return GoalEngine.activityXP(points: GoalEngine.activityDayPoints(after), pointXP: pointXP)
            - GoalEngine.activityXP(points: GoalEngine.activityDayPoints(amounts), pointXP: pointXP)
    }

    private var value: Double { Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0 }

    var body: some View {
        let _ = store.revision
        let pointXP = store.activityPointXP
        let amounts = store.todayActivityAmounts
        let gain = xpGain(amounts: amounts, pointXP: pointXP)
        let logs = store.todayActivities.filter { $0.kind == kind }.sorted { $0.loggedAt > $1.loggedAt }
        let maxAmount = GoalEngine.maxPointsPerActivity * kind.perPoint

        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField("0", text: $text)
                            .keyboardType(.decimalPad)
                            .font(.largeTitle.bold().monospacedDigit())
                            .focused($focused)
                        Text(ActivityFormat.unitLabel(kind)).font(.title3).foregroundStyle(.secondary)
                    }
                    HStack {
                        ForEach(ActivityFormat.quickPicks(kind), id: \.self) { v in
                            Button { text = ActivityFormat.number(v) } label: {
                                Text(ActivityFormat.number(v)).bold().frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    Button {
                        store.addActivity(kind, amount: ActivityFormat.stored(value, kind))
                        dismiss()
                    } label: {
                        Text(value > 0 ? "Add · +\(gain) XP" : "Add").bold().frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.done)
                    .disabled(value <= 0)
                } footer: {
                    Text("+\(pointXP) XP per \(ActivityFormat.perPoint(kind)), up to \(ActivityFormat.amount(maxAmount, kind)) a day. Rest-day activities can earn up to \(GoalEngine.activityXP(points: GoalEngine.maxPointsPerDay, pointXP: pointXP)) XP a day in total.")
                }
                if !logs.isEmpty {
                    Section("Today") {
                        ForEach(logs) { log in
                            HStack {
                                Text(log.loggedAt.formatted(date: .omitted, time: .shortened)).foregroundStyle(.secondary)
                                Spacer()
                                Text(ActivityFormat.amount(log.amount, kind)).monospacedDigit()
                            }
                        }
                        .onDelete { idx in idx.map { logs[$0] }.forEach(store.deleteActivity) }
                    }
                }
            }
            .navigationTitle(kind.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .onAppear { focused = true }
        }
    }
}
