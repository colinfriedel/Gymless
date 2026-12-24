import SwiftUI

/// Lifetime reps and best set per exercise, plus overall totals. Used on History and on profiles in Friends.
struct RecordsGrid: View {
    /// Nil for a friend whose app is too old to share them.
    let records: [FriendProfile.RecordLine]?
    let daysCleared: Int
    let longestStreak: Int
    let totalXP: Int
    let level: Int

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
            if let records, !records.isEmpty {
                GridRow {
                    Text("")
                    Text("Lifetime").font(.caption).foregroundStyle(.secondary)
                    Text("Best set").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(Array(records.enumerated()), id: \.offset) { _, r in
                    GridRow {
                        Label(r.name, systemImage: r.symbol).foregroundStyle(Theme.color(r.colorIndex)).lineLimit(1)
                        Text(r.lifetime.formatted()).monospacedDigit()
                        Text(r.bestSet.formatted()).monospacedDigit()
                    }
                }
                Divider().gridCellUnsizedAxes(.horizontal)
            }
            GridRow { Text("Days cleared"); Text("\(daysCleared)").monospacedDigit(); Text("") }
            GridRow { Text("Longest streak"); Text("\(longestStreak)").monospacedDigit(); Text("") }
            GridRow { Text("Total XP"); Text(totalXP.formatted()).monospacedDigit(); Text("Lv \(level)") }
        }
        .font(.subheadline)
    }
}
