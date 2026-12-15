import SwiftData
import SwiftUI
import WidgetKit

struct GoalEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> GoalEntry {
        GoalEntry(date: .now, snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (GoalEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
            return
        }
        completion(GoalEntry(date: .now, snapshot: load(at: .now)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<GoalEntry>) -> Void) {
        let now = Date.now
        let current = load(at: now)
        var entries = [GoalEntry(date: now, snapshot: current)]
        // Pre-compute the state right after the day rolls over.
        let rollover = current.nextRefresh
        if rollover < now.addingTimeInterval(36 * 3600) {
            let after = rollover.addingTimeInterval(5)
            entries.append(GoalEntry(date: after, snapshot: load(at: after)))
        }
        completion(Timeline(entries: entries, policy: .after(min(rollover.addingTimeInterval(60), now.addingTimeInterval(3 * 3600)))))
    }

    private func load(at date: Date) -> WidgetSnapshot {
        let container = SharedContainer.makeContainer()
        let context = ModelContext(container)
        return WidgetSnapshot.load(context: context, now: date)
    }
}

struct CircularView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            if snapshot.isTrainingDay {
                Circle()
                    .stroke(Color.primary.opacity(0.25), lineWidth: 4)
                    .padding(3)
                Circle()
                    .trim(from: 0, to: max(0.001, snapshot.progress))
                    .stroke(Color.primary, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(3)
            }
            Image(systemName: snapshot.isTrainingDay && snapshot.progress >= 1 ? "checkmark" : "figure.strengthtraining.functional")
                .font(.system(size: 20, weight: .semibold))
        }
        .widgetAccentable()
    }
}

struct RectangularView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: "figure.strengthtraining.functional")
                Text(snapshot.isTrainingDay ? "Training day" : "Rest day").font(.headline)
                Spacer()
                Image(systemName: "flame.fill")
                Text("\(snapshot.streak)").font(.headline.monospacedDigit())
            }
            .widgetAccentable()
            if snapshot.isTrainingDay {
                Text(snapshot.items.prefix(4).map { "\($0.total)/\($0.target)" }.joined(separator: " · "))
                    .font(.system(.body, design: .rounded).monospacedDigit())
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                ProgressView(value: snapshot.progress)
            } else {
                Text("Training tomorrow").font(.body).foregroundStyle(.secondary)
            }
        }
    }
}

struct StayFitWidget: Widget {
    // Kept from the app's first name so widgets already on a lock screen keep working.
    let kind = "DayBoardWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { entry in
            WidgetView(entry: entry)
                .widgetURL(URL(string: "gymless://today"))
                .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("Gymless")
        .description("Open Gymless in one tap. The ring shows today's progress.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular])
    }
}

struct WidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: GoalEntry

    var body: some View {
        switch family {
        case .accessoryRectangular: RectangularView(snapshot: entry.snapshot)
        default: CircularView(snapshot: entry.snapshot)
        }
    }
}

@main
struct StayFitWidgetBundle: WidgetBundle {
    var body: some Widget {
        StayFitWidget()
    }
}
