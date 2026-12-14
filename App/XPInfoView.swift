import SwiftUI

/// Explains XP and levels using the live rules from GoalEngine and the user's own goal.
struct XPInfoView: View {
    @Environment(TrainingStore.self) private var store
    @Environment(Friends.self) private var friends
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let p = store.progress
        NavigationStack {
            List {
                levelSection(p)
                todaySection
                worthSection
                rulesSection
                levelsSection(level: p.level)
            }
            .navigationTitle("How XP works")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    // MARK: Level

    private func levelSection(_ p: PlayerProgress) -> some View {
        Section {
            VStack(spacing: 10) {
                Text("Level \(p.level)").font(.largeTitle.bold())
                Text(GoalEngine.displayTitle(chosen: friends.titleChoice, level: p.level))
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.yellow)
                ProgressView(value: Double(p.xpIntoLevel), total: Double(max(1, p.xpForNextLevel)))
                    .tint(Theme.done)
                HStack {
                    Text("\(p.xpIntoLevel) / \(p.xpForNextLevel) XP")
                    Spacer()
                    Text("\(p.xpForNextLevel - p.xpIntoLevel) to level \(p.level + 1)")
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                Text("\(p.totalXP.formatted()) XP total").font(.footnote).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
    }

    // MARK: Today

    @ViewBuilder
    private var todaySection: some View {
        Section {
            if let parts = store.lastResult.days[store.today]?.xpParts, store.isTrainingDay, parts.total > 0 {
                row("Reps logged", parts.reps)
                if parts.targets > 0 { row("Targets hit", parts.targets) }
                if parts.cleared > 0 { row("All targets done", parts.cleared) }
                if parts.early > 0 { row("Done before 6 PM", parts.early) }
                if parts.bestSets > 0 { row("New best sets", parts.bestSets) }
                if parts.newGoal > 0 { row("New goal bonus", parts.newGoal) }
                HStack {
                    Text("Total").bold()
                    Spacer()
                    Text("+\(parts.total) XP").bold().monospacedDigit().foregroundStyle(Theme.done)
                }
            } else if store.isTrainingDay {
                Text("Log reps to start earning XP today.").foregroundStyle(.secondary)
            } else if let xp = store.lastResult.days[store.today]?.xpParts.activities, xp > 0 {
                row("Rest-day activities", xp)
                HStack {
                    Text("Total").bold()
                    Spacer()
                    Text("+\(xp) XP").bold().monospacedDigit().foregroundStyle(Theme.done)
                }
            } else {
                Text("Rest day. A run, a walk or some reading earns extra XP.").foregroundStyle(.secondary)
            }
        } header: {
            Text("Today")
        } footer: {
            Text("Achievements earned today add \(GoalEngine.achievementXP) XP each on top.")
        }
    }

    // MARK: What your goal is worth

    private var worthSection: some View {
        let targets = store.isTrainingDay ? store.todayTargets : store.currentTargets(for: store.today)
        let exercises = store.exercises.filter { targets[$0.key, default: 0] > 0 }
        let totalTarget = targets.values.reduce(0, +)
        var targetBonuses = 0
        for ex in exercises { targetBonuses += GoalEngine.targetBonus(target: targets[ex.key, default: 0]) }
        let clear: Int = GoalEngine.clearBonus(totalTarget: totalTarget)
        let early: Int = GoalEngine.earlyBonus(totalTarget: totalTarget)
        let fullDay: Int = totalTarget + targetBonuses + clear + early
        return Section {
            row("Each rep", GoalEngine.xpPerRep)
            ForEach(exercises) { ex in
                let t = targets[ex.key, default: 0]
                row("Hit \(t) \(ex.name.lowercased())", GoalEngine.targetBonus(target: t))
            }
            row("Hit every target", GoalEngine.clearBonus(totalTarget: totalTarget))
            row("…before 6 PM", GoalEngine.earlyBonus(totalTarget: totalTarget))
            row("Beat your best single set", GoalEngine.bestSetXP)
            HStack {
                Text("After raising a goal")
                Spacer()
                Text("+\(GoalEngine.newGoalBonusPercent)% for \(GoalEngine.newGoalDays) days").monospacedDigit().foregroundStyle(.secondary)
            }
            row("Each achievement", GoalEngine.achievementXP)
            row("Rest-day activity point", GoalEngine.activityPointXP(fullDay: fullDay))
        } header: {
            Text("What your goal is worth")
        } footer: {
            Text("A full day at your current goal, done before 6 PM, is worth about \(fullDay) XP. Bigger goals earn bigger bonuses.")
        }
    }

    // MARK: Rules

    private var rulesSection: some View {
        Section("How bonuses are worked out") {
            rule("Each rep", "1 XP, including reps past your target.")
            rule("Hitting a target", "10 XP plus 10% of that exercise's target.")
            rule("Hitting every target", "50 XP plus 25% of the day's total target.")
            rule("Before 6 PM", "10 XP plus 5% of the day's total target.")
            rule("Best set", "\(GoalEngine.bestSetXP) XP whenever you beat your biggest single set for an exercise.")
            rule("New goal bonus", "Raise a target above your best-ever target and that exercise's reps earn \(GoalEngine.newGoalBonusPercent)% extra XP for \(GoalEngine.newGoalDays) days. Applies to automatic increases too.")
            rule("Rest-day activities", "Optional extra XP on rest days. Each point is worth \(GoalEngine.activityPointPercent)% of a full training day (at least \(GoalEngine.activityPointMinXP) XP). 1 point per mile run or hiked, 2 miles walked, 3 miles biked, 400 yards swum, 10 minutes of meditation, 20 minutes of reading or a journal page. Up to \(Int(GoalEngine.maxPointsPerActivity)) points per activity and \(Int(GoalEngine.maxPointsPerDay)) per day. They never count toward your goal or streak.")
            rule("Achievements", "\(GoalEngine.achievementXP) XP each. They're scaled to your targets, so they're about as hard for everyone.")
        }
    }

    // MARK: Levels

    private func levelsSection(level: Int) -> some View {
        Section {
            ForEach(level..<(level + 4), id: \.self) { n in
                HStack {
                    Text("Level \(n) → \(n + 1)")
                    Spacer()
                    Text("\(GoalEngine.xpToAdvance(from: n)) XP").monospacedDigit().foregroundStyle(.secondary)
                }
            }
            if let next = GoalEngine.nextTitleLevel(after: level),
               let title = GoalEngine.levelTitles.first(where: { $0.level == next }) {
                HStack {
                    Image(systemName: "rosette").foregroundStyle(.yellow)
                    Text("Level \(next) unlocks the title \(title.title)")
                }
                .font(.subheadline)
            }
        } header: {
            Text("Levels")
        } footer: {
            Text("Each level takes 100 XP more than the one before: 300 XP for level 2, 400 for level 3, and so on.")
        }
    }

    private func row(_ label: String, _ xp: Int) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text("+\(xp)").monospacedDigit().foregroundStyle(.secondary)
        }
    }

    private func rule(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.subheadline.bold())
            Text(text).font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}
