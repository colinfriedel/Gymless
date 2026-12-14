import SwiftUI

/// Full-screen "All done" moment: marker strokes wipe across each exercise, XP counts up.
struct CelebrationView: View {
    @Environment(TrainingStore.self) private var store
    let celebration: Celebration
    let onDismiss: () -> Void

    @State private var wipe: [CGFloat] = Array(repeating: 0, count: 12)
    @State private var titleIn = false
    @State private var xpShown = 0
    @State private var haptic = 0

    var body: some View {
        ZStack {
            Color.black.opacity(0.97).ignoresSafeArea()
            VStack(spacing: 28) {
                Text("ALL DONE!")
                    .font(.system(size: 40, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 6)
                    .background(alignment: .leading) {
                        GeometryReader { geo in
                            // Highlighter swipe behind the title.
                            Capsule()
                                .fill(Theme.done.opacity(0.55))
                                .frame(width: titleIn ? geo.size.width : 0)
                                .rotationEffect(.degrees(-2))
                        }
                    }
                    .scaleEffect(titleIn ? 1 : 0.7)
                    .opacity(titleIn ? 1 : 0)

                VStack(spacing: store.todayExercises.count > 4 ? 4 : 18) {
                    ForEach(Array(store.todayExercises.prefix(12).enumerated()), id: \.element.id) { i, ex in
                        ZStack(alignment: .leading) {
                            HStack {
                                Image(systemName: ex.symbol).frame(width: 30)
                                Text(ex.name).font(.title3.bold()).lineLimit(1)
                                Spacer()
                                Text("\(store.todayTotals[ex.key, default: 0])/\(store.todayTargets[ex.key, default: 0])")
                                    .font(.title3.monospacedDigit())
                            }
                            .foregroundStyle(.white.opacity(0.9))
                            .padding(.horizontal, 6)
                            MarkerStroke()
                                .trim(from: 0, to: wipe[i])
                                .stroke(ex.color, style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
                                .frame(height: 24)
                        }
                        .frame(height: 40)
                    }
                }
                .padding(.horizontal, 34)

                VStack(spacing: 6) {
                    Text("+\(xpShown) XP")
                        .font(.system(size: 46, weight: .heavy, design: .rounded).monospacedDigit())
                        .foregroundStyle(.yellow)
                        .contentTransition(.numericText(value: Double(xpShown)))
                    HStack(spacing: 6) {
                        Image(systemName: "flame.fill").foregroundStyle(.orange)
                        Text("Streak \(celebration.streak)  (+1)")
                            .font(.headline)
                            .foregroundStyle(.white)
                    }
                    .opacity(xpShown == celebration.xp ? 1 : 0)
                }

                Text("Tap to continue")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.5))
                    .padding(.top, 10)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onDismiss)
        .sensoryFeedback(.success, trigger: haptic)
        .task { await run() }
    }

    private func run() async {
        haptic += 1
        withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) { titleIn = true }
        for i in 0..<min(12, store.todayExercises.count) {
            try? await Task.sleep(for: .milliseconds(220))
            withAnimation(.easeOut(duration: 0.45)) { wipe[i] = 1 }
        }
        try? await Task.sleep(for: .milliseconds(400))
        let steps = 30
        for step in 1...steps {
            withAnimation(.snappy(duration: 0.05)) {
                xpShown = celebration.xp * step / steps
            }
            try? await Task.sleep(for: .milliseconds(35))
        }
    }
}

/// A slightly wavy marker line across the row.
struct MarkerStroke: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let y = rect.midY
        p.move(to: CGPoint(x: rect.minX, y: y + 3))
        p.addCurve(to: CGPoint(x: rect.maxX, y: y - 4),
                   control1: CGPoint(x: rect.width * 0.35, y: y - 6),
                   control2: CGPoint(x: rect.width * 0.65, y: y + 6))
        return p
    }
}
