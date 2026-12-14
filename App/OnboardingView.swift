import SwiftUI

struct OnboardingView: View {
    @Environment(TrainingStore.self) private var store
    @State private var page = 0
    @State private var picks: [PickedExercise] = ExercisePreset.all.enumerated().map { i, p in
        PickedExercise(preset: p, selected: i < 3, target: p.target)
    }
    @State private var customName = ""
    @State private var rampUp = false
    @State private var todayIsTraining = true

    struct PickedExercise: Identifiable {
        var preset: ExercisePreset
        var selected: Bool
        var target: Int
        var id: String { preset.name }
    }

    private var chosen: [ExercisePreset] {
        picks.filter(\.selected).map { ExercisePreset(name: $0.preset.name, target: $0.target, symbol: $0.preset.symbol) }
    }

    var body: some View {
        VStack {
            HStack {
                Spacer()
                Button("Skip") { finish() }.padding()
            }
            TabView(selection: $page) {
                welcome.tag(0)
                exercisesPage.tag(1)
                trainingToday.tag(2)
                notifications.tag(3)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))
        }
        .interactiveDismissDisabled()
    }

    private func pageLayout<Content: View>(symbol: String, title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 22) {
            Spacer()
            Image(systemName: symbol)
                .font(.system(size: 64))
                .foregroundStyle(Color.accentColor)
            Text(title)
                .font(.largeTitle.bold())
                .multilineTextAlignment(.center)
            content()
            Spacer()
            Spacer()
        }
        .padding(.horizontal, 28)
    }

    private func bigButton(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).font(.headline).multilineTextAlignment(.leading)
                Spacer()
                if selected { Image(systemName: "checkmark.circle.fill") }
            }
            .padding()
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(RoundedRectangle(cornerRadius: 16).fill(selected ? Color.accentColor.opacity(0.25) : Color(.secondarySystemBackground)))
        }
        .buttonStyle(.plain)
    }

    private func next() { withAnimation { page += 1 } }

    private var welcome: some View {
        pageLayout(symbol: "figure.strengthtraining.functional", title: "Welcome to StayFit") {
            Text("Every other day is a training day: spread your reps through the day until every daily target is done.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Next", action: next).buttonStyle(.borderedProminent).controlSize(.large)
        }
    }

    private var exercisesPage: some View {
        VStack(spacing: 12) {
            Text("Your daily goal")
                .font(.largeTitle.bold())
                .padding(.top, 8)
            Text("Pick exercises and set a target for each. You can change these anytime in Settings.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
            List {
                Section {
                    ForEach($picks) { $pick in
                        HStack(spacing: 12) {
                            Button {
                                pick.selected.toggle()
                            } label: {
                                Image(systemName: pick.selected ? "checkmark.circle.fill" : "circle")
                                    .font(.title2)
                                    .foregroundStyle(pick.selected ? Color.accentColor : .secondary)
                            }
                            .buttonStyle(.plain)
                            Text(pick.preset.name)
                            Spacer()
                            if pick.selected {
                                Stepper("\(pick.target)", value: $pick.target, in: 5...1000, step: 5)
                                    .monospacedDigit()
                                    .fixedSize()
                            }
                        }
                        .frame(minHeight: 44)
                    }
                    HStack {
                        TextField("Add your own", text: $customName)
                            .onSubmit(addCustom)
                        Button("Add", action: addCustom)
                            .disabled(customName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                Section {
                    Toggle(isOn: $rampUp) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Ramp up over 7 weeks")
                            Text("Start at 50% of each target and build to 100%.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            Button("Next", action: next)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(chosen.isEmpty)
                .padding(.bottom, 44)
        }
    }

    private func addCustom() {
        let name = customName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !picks.contains(where: { $0.preset.name.lowercased() == name.lowercased() }) else { return }
        picks.append(PickedExercise(preset: ExercisePreset(name: name, target: 50, symbol: "figure.strengthtraining.traditional"),
                                    selected: true, target: 50))
        customName = ""
    }

    private var trainingToday: some View {
        pageLayout(symbol: "calendar.badge.checkmark", title: "Is today a training day?") {
            bigButton("Yes, train today", selected: todayIsTraining) { todayIsTraining = true; next() }
            bigButton("No, start tomorrow", selected: !todayIsTraining) { todayIsTraining = false; next() }
        }
    }

    private var notifications: some View {
        pageLayout(symbol: "bell.badge.fill", title: "Reminders") {
            Text("StayFit nudges you at 10, 1, 4 and 7 on training days with what's left, plus a last call at 8:30. Nothing on rest days.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 8) {
                Label("Add the lock screen icon", systemImage: "lock.iphone").font(.headline)
                Text("Long-press the lock screen → Customize → Lock Screen → tap the widget area → add StayFit.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 16) {
                    Spacer()
                    ZStack {
                        Circle().stroke(Color.primary.opacity(0.2), lineWidth: 4)
                        Circle().trim(from: 0, to: 0.62).stroke(Color.primary, style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90))
                        Image(systemName: "figure.strengthtraining.functional").font(.title2)
                    }
                    .frame(width: 58, height: 58)
                    Text("62/100 · 120/200 · 40/100")
                        .font(.caption.monospacedDigit())
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color(.tertiarySystemFill)))
                    Spacer()
                }
                .padding(.top, 4)
            }
            .padding()
            .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemBackground)))
            Button("Turn on reminders & start") { finish() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        }
    }

    private func finish() {
        let list = chosen.isEmpty ? Array(ExercisePreset.all.prefix(3)) : chosen
        store.finishOnboarding(exercises: list, rampUp: rampUp, todayIsTraining: todayIsTraining)
        Task {
            _ = await Reminders.requestPermission()
            store.refresh(announce: false)
        }
    }
}
