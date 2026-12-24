import SwiftUI

enum Theme {
    static let done = Color(red: 0.2, green: 0.85, blue: 0.45)
    static let tile = Color(.secondarySystemBackground)

    static let palette: [Color] = [
        Color(red: 1.0, green: 0.58, blue: 0.2),   // orange
        Color(red: 0.25, green: 0.7, blue: 1.0),   // blue
        Color(red: 0.85, green: 0.4, blue: 1.0),   // purple
        Color(red: 1.0, green: 0.36, blue: 0.45),  // red
        Color(red: 1.0, green: 0.8, blue: 0.2),    // yellow
        Color(red: 0.3, green: 0.85, blue: 0.85),  // teal
        Color(red: 0.55, green: 0.55, blue: 1.0),  // indigo
        Color(red: 1.0, green: 0.5, blue: 0.8),    // pink
    ]

    static func color(_ index: Int) -> Color { palette[((index % palette.count) + palette.count) % palette.count] }

    static let symbols = [
        "figure.climbing", "figure.strengthtraining.functional", "figure.core.training",
        "figure.strengthtraining.traditional", "figure.cross.training", "figure.step.training",
        "figure.mixed.cardio", "figure.flexibility", "figure.run", "figure.jumprope",
        "dumbbell.fill", "bolt.fill",
    ]
}

extension Exercise {
    var color: Color { Theme.color(colorIndex) }
}

/// Starting suggestions offered in onboarding and when adding an exercise.
struct ExercisePreset: Identifiable, Hashable {
    let name: String
    let target: Int
    let symbol: String
    var id: String { name }

    static let all: [ExercisePreset] = [
        ExercisePreset(name: "Pullups", target: 100, symbol: "figure.climbing"),
        ExercisePreset(name: "Pushups", target: 200, symbol: "figure.strengthtraining.functional"),
        ExercisePreset(name: "Situps", target: 100, symbol: "figure.core.training"),
        ExercisePreset(name: "Squats", target: 100, symbol: "figure.strengthtraining.traditional"),
        ExercisePreset(name: "Dips", target: 50, symbol: "figure.strengthtraining.functional"),
        ExercisePreset(name: "Lunges", target: 100, symbol: "figure.step.training"),
        ExercisePreset(name: "Burpees", target: 50, symbol: "figure.mixed.cardio"),
        ExercisePreset(name: "Crunches", target: 100, symbol: "figure.core.training"),
    ]
}

struct ProgressRing: View {
    var progress: Double
    var pace: Double?
    var color: Color
    var lineWidth: CGFloat = 10

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(1, max(0, progress)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.6, dampingFraction: 0.8), value: progress)
            if let pace, pace > 0, pace < 1 {
                // Small tick at the current pace point.
                GeometryReader { geo in
                    let r = min(geo.size.width, geo.size.height) / 2
                    Capsule()
                        .fill(Color.primary.opacity(0.85))
                        .frame(width: 3, height: lineWidth + 6)
                        .offset(y: -r)
                        .rotationEffect(.degrees(360 * pace))
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                }
            }
        }
    }
}

extension Date {
    var shortTime: String { formatted(date: .omitted, time: .shortened) }
    var dayLabel: String { formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) }
}

func minutesToDate(_ minutes: Int) -> Date {
    Calendar.current.date(byAdding: .minute, value: minutes, to: Calendar.current.startOfDay(for: .now)) ?? .now
}

func dateToMinutes(_ date: Date) -> Int {
    let c = Calendar.current.dateComponents([.hour, .minute], from: date)
    return (c.hour ?? 0) * 60 + (c.minute ?? 0)
}

func formatMinutes(_ minutes: Int) -> String { minutesToDate(minutes).shortTime }

func statusLabel(_ s: DayStatus) -> String {
    switch s {
    case .cleared: return "Cleared ✓"
    case .partial: return "Partial"
    case .missed: return "Missed"
    case .inProgress: return "In progress"
    case .rest: return "Rest"
    }
}
