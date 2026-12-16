import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(TrainingStore.self) private var store
    @Environment(Friends.self) private var friends
    @State private var confirmDeleteFriends = false
    @State private var exportURL: URL?
    @State private var importing = false
    @State private var message: String?
    @State private var confirmImport: Backup?
    @State private var addingExercise = false
    @State private var removing: Exercise?

    var body: some View {
        NavigationStack {
            Form {
                goalSection
                rampSection
                progressionSection
                scheduleSection
                paceSection
                activitiesSection
                remindersSection
                dataSection
                if friends.sharing { friendsAccountSection }
                aboutSection
            }
            .navigationTitle("Settings")
            .toolbar { EditButton() }
            .sheet(isPresented: $addingExercise) { AddExerciseSheet() }
            .sheet(item: Binding(get: { exportURL.map(ShareItem.init) }, set: { if $0 == nil { exportURL = nil } })) { item in
                ShareSheet(items: [item.url])
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { handleImport($0) }
            .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            }
            .confirmationDialog("Replace all data with this backup?", isPresented: Binding(get: { confirmImport != nil }, set: { if !$0 { confirmImport = nil } }), titleVisibility: .visible) {
                Button("Replace all data", role: .destructive) {
                    if let b = confirmImport {
                        store.replaceAll(with: b)
                        message = "Imported \(b.entries.count) entries."
                    }
                    confirmImport = nil
                }
            } message: {
                Text("Your current exercises, training days and entries will be replaced.")
            }
            .confirmationDialog("Remove \(removing?.name ?? "") from your daily goal?",
                                isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                                titleVisibility: .visible) {
                Button("Remove", role: .destructive) {
                    if let ex = removing { store.removeExercise(ex) }
                    removing = nil
                }
            } message: {
                Text("Its history and lifetime totals are kept.")
            }
            .confirmationDialog("Delete your Friends account?", isPresented: $confirmDeleteFriends, titleVisibility: .visible) {
                Button("Delete Friends account", role: .destructive) {
                    Task {
                        if let e = await friends.deleteAccount() { message = "Couldn't delete your account. \(e)" }
                        else { message = "Your Friends account was deleted." }
                    }
                }
            } message: {
                Text(DeleteAccountText.message)
            }
        }
    }

    // MARK: Daily goal

    private var goalSection: some View {
        Section {
            ForEach(store.exercises) { ex in
                NavigationLink {
                    ExerciseEditor(exercise: ex) { removing = ex }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: ex.symbol)
                            .foregroundStyle(ex.color)
                            .frame(width: 28)
                        Text(ex.name)
                        Spacer()
                        VStack(alignment: .trailing, spacing: 1) {
                            Text("\(ex.target) / day").monospacedDigit()
                            if store.prefs.rampEnabled && store.rampPercentToday < 100 {
                                Text("today \(GoalEngine.ramped(ex.target, percent: store.rampPercentToday))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .foregroundStyle(.secondary)
                    }
                }
                .swipeActions {
                    Button(role: .destructive) { removing = ex } label: { Label("Remove", systemImage: "trash") }
                }
            }
            .onMove { store.moveExercises(from: $0, to: $1) }
            Button {
                addingExercise = true
            } label: {
                Label("Add exercise", systemImage: "plus.circle.fill")
            }
        } header: {
            Text("Daily goal")
        } footer: {
            Text("Tap an exercise to change its target, icon or alternates. Tap Edit to reorder.")
        }
    }

    // MARK: Ramp

    private var rampSection: some View {
        let p = store.prefs
        return Section {
            Toggle("Ramp up", isOn: Binding(get: { p.rampEnabled }, set: {
                if $0 && !p.rampEnabled {
                    // Turning the ramp on starts it from week 1 today.
                    p.programStartDate = store.today
                }
                p.rampEnabled = $0
                store.targetsChanged()
            }))
            if p.rampEnabled {
                LabeledContent("This week", value: store.rampFinished
                               ? "Full targets"
                               : "Week \(store.rampWeek) of \(p.rampWeeks) · \(store.rampPercentToday)%")
                Stepper("Length: \(p.rampWeeks) weeks", value: Binding(get: { p.rampWeeks }, set: {
                    p.rampWeeks = $0
                    store.targetsChanged()
                }), in: 2...16)
                Stepper("Start at \(p.rampStartPercent)%", value: Binding(get: { p.rampStartPercent }, set: {
                    p.rampStartPercent = $0
                    store.targetsChanged()
                }), in: 10...90, step: 5)
                rampPreview
                HStack {
                    Button {
                        store.shiftRamp(weeks: -1)
                    } label: {
                        Label("Back a week", systemImage: "backward.end")
                    }
                    .disabled(store.rampWeek <= 1)
                    Spacer()
                    Button {
                        store.shiftRamp(weeks: 1)
                    } label: {
                        Label("Skip a week", systemImage: "forward.end")
                    }
                    .disabled(store.rampFinished)
                }
                .buttonStyle(.borderless)
                Button("Restart from week 1") {
                    p.programStartDate = store.today
                    store.targetsChanged()
                }
            }
        } header: {
            Text("Ramp up")
        } footer: {
            if p.rampEnabled {
                Text("Builds from \(p.rampStartPercent)% to your full targets over \(p.rampWeeks) weeks. Skip ahead if it feels too easy. Past days keep the targets they had.")
            } else {
                Text("Start lighter and build up to your full targets over a few weeks.")
            }
        }
    }

    /// One small cell per ramp week, with this week highlighted.
    private var rampPreview: some View {
        let plan = GoalEngine.rampPlan(start: store.prefs.rampStartPercent, weeks: store.prefs.rampWeeks)
        let current = min(store.rampWeek, plan.count)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(plan.enumerated()), id: \.offset) { i, pct in
                    VStack(spacing: 2) {
                        Text("W\(i + 1)").font(.caption2).foregroundStyle(.secondary)
                        Text("\(pct)%").font(.caption.monospacedDigit().bold())
                    }
                    .padding(.horizontal, 6).padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 8)
                        .fill(i + 1 == current ? Theme.done.opacity(0.3) : Color.secondary.opacity(0.12)))
                }
            }
        }
    }

    // MARK: Getting harder

    private var progressionSection: some View {
        let p = store.prefs
        return Section {
            Toggle("Automatic increases", isOn: Binding(get: { p.progressionEnabled }, set: {
                if $0 && !p.progressionEnabled { p.lastProgressionDate = store.today }
                p.progressionEnabled = $0
                store.settingsChanged()
            }))
            if p.progressionEnabled {
                Stepper("+\(p.progressionPercent)% each time", value: Binding(get: { p.progressionPercent }, set: {
                    p.progressionPercent = $0
                    store.settingsChanged()
                }), in: 1...25)
                Stepper(p.progressionWeeks == 1 ? "Every week" : "Every \(p.progressionWeeks) weeks",
                        value: Binding(get: { p.progressionWeeks }, set: {
                    p.progressionWeeks = $0
                    store.settingsChanged()
                }), in: 1...8)
                if let next = store.nextProgressionDate {
                    LabeledContent("Next increase", value: next.formatted(.dateTime.weekday(.abbreviated).month().day()))
                }
            }
            Toggle("Suggest bigger goals", isOn: prefBinding(\.suggestRaises))
        } header: {
            Text("Getting harder")
        } footer: {
            Text("Automatic increases raise every target by \(p.progressionPercent)% (rounded up) on a schedule, starting after any ramp-up. Suggestions appear when a goal looks easy: the same target hit 30 days running, big single sets, or finishing before noon most days. Raising a goal above your best earns \(GoalEngine.newGoalBonusPercent)% bonus XP on that exercise for \(GoalEngine.newGoalDays) days.")
        }
    }

    // MARK: Schedule

    private var scheduleSection: some View {
        Section {
            LabeledContent("Today", value: store.isTrainingDay ? "Training day" : "Rest day")
            LabeledContent("Next training day", value: nextTrainingLabel)
            if store.isTrainingDay {
                Button("Make today a rest day") { store.makeTodayRest() }
            } else {
                Button("Make today a training day") { store.makeTodayTraining() }
            }
            Picker("Day ends at", selection: Binding(get: { store.prefs.dayEndsHour }, set: {
                store.prefs.dayEndsHour = $0
                store.settingsChanged()
            })) {
                ForEach(0...4, id: \.self) { h in
                    Text(h == 0 ? "12 AM" : "\(h) AM").tag(h)
                }
            }
        } header: {
            Text("Schedule")
        } footer: {
            Text("Reps logged before this hour count for the previous day.")
        }
    }

    private var nextTrainingLabel: String {
        let engine = store.engine
        if store.isTrainingDay && store.todayEntries.isEmpty { return "Today (moves to tomorrow if skipped)" }
        let next: Date = store.isTrainingDay ? engine.addDays(2, to: store.today) : store.prefs.nextTrainingDate
        return engine.daysBetween(store.today, next) == 1 ? "Tomorrow" : next.dayLabel
    }

    // MARK: Reminders

    private var remindersSection: some View {
        Section {
            Toggle("Reminders", isOn: prefBinding(\.remindersEnabled))
            if store.prefs.remindersEnabled {
                ForEach(Array(store.prefs.reminderMinutes.sorted().enumerated()), id: \.offset) { _, minutes in
                    DatePicker("Reminder", selection: Binding(get: { minutesToDate(minutes) }, set: { new in
                        var list = store.prefs.reminderMinutes
                        if let i = list.firstIndex(of: minutes) { list[i] = dateToMinutes(new) }
                        store.prefs.reminderMinutes = list.sorted()
                        store.settingsChanged()
                    }), displayedComponents: .hourAndMinute)
                    .swipeActions {
                        if store.prefs.reminderMinutes.count > 1 {
                            Button(role: .destructive) {
                                store.prefs.reminderMinutes.removeAll { $0 == minutes }
                                store.settingsChanged()
                            } label: { Label("Delete", systemImage: "trash") }
                        }
                    }
                }
                Button("Add reminder") {
                    let last = store.prefs.reminderMinutes.max() ?? 600
                    store.prefs.reminderMinutes.append(min(last + 60, 23 * 60))
                    store.settingsChanged()
                }
                DatePicker("Last call", selection: Binding(get: { minutesToDate(store.prefs.lastCallMinutes) }, set: {
                    store.prefs.lastCallMinutes = dateToMinutes($0)
                    store.settingsChanged()
                }), displayedComponents: .hourAndMinute)
                if store.prefs.paceEnabled {
                    Toggle("Skip when on pace", isOn: prefBinding(\.skipRemindersWhenOnPace))
                }
                Toggle("Rest-day note", isOn: prefBinding(\.restDayNote))
            }
        } header: {
            Text("Reminders")
        } footer: {
            Text(store.prefs.paceEnabled
                 ? "Swipe a time to remove it. Pace runs from the first reminder to last call."
                 : "Swipe a time to remove it.")
        }
    }

    private var activitiesSection: some View {
        Section {
            Toggle("Rest-day activities", isOn: prefBinding(\.activitiesEnabled))
        } footer: {
            Text("On rest days, log a run, walk, ride, swim, hike, meditation, reading or a journal page for extra XP. Optional: it never counts toward your goal or streak.")
        }
    }

    private var paceSection: some View {
        Section {
            Toggle("Pace tracking", isOn: prefBinding(\.paceEnabled))
        } footer: {
            Text("Shows whether you're on track to finish by last call, adds a pace marker to each ring, and can skip reminders when you're ahead. Turn it off to just see what's left.")
        }
    }

    private func prefBinding(_ key: ReferenceWritableKeyPath<Preferences, Bool>) -> Binding<Bool> {
        Binding(get: { store.prefs[keyPath: key] }, set: {
            store.prefs[keyPath: key] = $0
            store.settingsChanged()
        })
    }

    // MARK: About

    private var aboutSection: some View {
        Section {
            Link(destination: SiteLinks.support) {
                Label("Help and support", systemImage: "questionmark.circle")
            }
            Link(destination: SiteLinks.privacy) {
                Label("Privacy Policy", systemImage: "hand.raised")
            }
            Link(destination: SiteLinks.email) {
                Label("Contact the developer", systemImage: "envelope")
            }
        } header: {
            Text("About")
        } footer: {
            Text("Gymless \(SiteLinks.version)")
        }
    }

    // MARK: Friends account

    private var friendsAccountSection: some View {
        Section {
            Button("Delete Friends account", role: .destructive) { confirmDeleteFriends = true }
        } header: {
            Text("Friends account")
        } footer: {
            Text(friends.myUsername.map { "Signed in as @\($0) through iCloud." } ?? "Uses your iCloud account.")
        }
    }

    // MARK: Data

    private var dataSection: some View {
        Section("Data") {
            Button("Export all data (JSON)") { export() }
            Button("Import JSON…") { importing = true }
            Button("Recompute stats") {
                store.recompute(announce: false)
                message = "Stats recomputed."
            }
        }
    }

    private func export() {
        do {
            let data = try Backup.encoder().encode(Backup(store: store))
            let stamp = store.today.formatted(.iso8601.year().month().day())
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("Gymless-\(stamp).json")
            try data.write(to: url)
            exportURL = url
        } catch {
            message = "Export failed: \(error.localizedDescription)"
        }
    }

    private func handleImport(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                confirmImport = try Backup.decoder().decode(Backup.self, from: Data(contentsOf: url))
            } catch {
                message = "That file isn't a Gymless backup."
            }
        case .failure(let error):
            message = error.localizedDescription
        }
    }
}

private struct ShareItem: Identifiable {
    let url: URL
    var id: URL { url }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

// MARK: - Exercise editor

struct ExerciseEditor: View {
    @Environment(TrainingStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Bindable var exercise: Exercise
    let onRemove: () -> Void
    @State private var newAlternate = ""
    @State private var targetText = ""
    /// The target when the editor opened, so closing it logs one change rather than every keystroke.
    @State private var openingTarget = 0

    var body: some View {
        Form {
            Section("Name") {
                TextField("Name", text: $exercise.name)
            }
            Section {
                HStack {
                    TextField("Target", text: $targetText)
                        .keyboardType(.numberPad)
                        .font(.title3.monospacedDigit())
                        .onChange(of: targetText) { _, new in
                            if let v = Int(new.filter(\.isNumber)), v > 0 {
                                exercise.target = min(v, 9999)
                                store.targetsChanged()
                            }
                        }
                    Stepper("", value: Binding(get: { exercise.target }, set: {
                        exercise.target = max(1, $0)
                        targetText = String(exercise.target)
                        store.targetsChanged()
                    }), in: 1...9999, step: 5)
                    .labelsHidden()
                }
            } header: {
                Text("Daily target (reps)")
            } footer: {
                if store.prefs.rampEnabled && store.rampPercentToday < 100 {
                    Text("Ramp week \(store.rampWeek): today's target is \(GoalEngine.ramped(exercise.target, percent: store.rampPercentToday)).")
                } else {
                    Text("Raising it above your best-ever target earns \(GoalEngine.newGoalBonusPercent)% bonus XP on this exercise for \(GoalEngine.newGoalDays) days.")
                }
            }
            Section("Color") {
                HStack(spacing: 10) {
                    ForEach(Theme.palette.indices, id: \.self) { i in
                        Circle()
                            .fill(Theme.palette[i])
                            .frame(width: 30, height: 30)
                            .overlay { if exercise.colorIndex == i { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.black) } }
                            .onTapGesture { exercise.colorIndex = i }
                    }
                }
                .padding(.vertical, 4)
            }
            Section("Icon") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
                    ForEach(Theme.symbols, id: \.self) { s in
                        Image(systemName: s)
                            .font(.title3)
                            .frame(width: 40, height: 40)
                            .background(RoundedRectangle(cornerRadius: 10).fill(exercise.symbol == s ? exercise.color.opacity(0.3) : Color.clear))
                            .foregroundStyle(exercise.symbol == s ? exercise.color : .secondary)
                            .onTapGesture { exercise.symbol = s }
                    }
                }
                .padding(.vertical, 4)
            }
            Section {
                ForEach(exercise.alternates, id: \.self) { Text($0) }
                    .onDelete { exercise.alternates.remove(atOffsets: $0) }
                HStack {
                    TextField("Add alternate (e.g. Chin-ups)", text: $newAlternate)
                        .onSubmit(addAlternate)
                    Button("Add", action: addAlternate)
                        .disabled(newAlternate.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: {
                Text("Alternates (optional)")
            } footer: {
                Text("Variations you can pick when logging. Their reps count 1:1 toward \(exercise.name.lowercased()).")
            }
            Section {
                Button("Remove from daily goal", role: .destructive) {
                    dismiss()
                    onRemove()
                }
            }
        }
        .navigationTitle(exercise.name.isEmpty ? "Exercise" : exercise.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            targetText = String(exercise.target)
            openingTarget = exercise.target
        }
        .onDisappear {
            if exercise.target != openingTarget {
                store.logGoalChange(exercise, from: openingTarget)
                store.recompute(announce: true)
                openingTarget = exercise.target
            }
        }
        .onDisappear {
            if exercise.name.trimmingCharacters(in: .whitespaces).isEmpty { exercise.name = "Exercise" }
            store.settingsChanged()
        }
    }

    private func addAlternate() {
        let name = newAlternate.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !exercise.alternates.contains(name) else { return }
        exercise.alternates.append(name)
        newAlternate = ""
    }
}

// MARK: - Add exercise

struct AddExerciseSheet: View {
    @Environment(TrainingStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var target = 50
    @State private var symbol = "figure.strengthtraining.traditional"

    var body: some View {
        let existing = Set(store.exercises.map { $0.name.lowercased() })
        let presets = ExercisePreset.all.filter { !existing.contains($0.name.lowercased()) }
        NavigationStack {
            Form {
                Section("Your own") {
                    TextField("Exercise name", text: $name)
                    Stepper("Daily target: \(target)", value: $target, in: 1...9999, step: 5)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
                        ForEach(Theme.symbols, id: \.self) { s in
                            Image(systemName: s)
                                .font(.title3)
                                .frame(width: 40, height: 40)
                                .background(RoundedRectangle(cornerRadius: 10).fill(symbol == s ? Color.accentColor.opacity(0.3) : Color.clear))
                                .foregroundStyle(symbol == s ? Color.accentColor : .secondary)
                                .onTapGesture { symbol = s }
                        }
                    }
                    Button("Add \(name.trimmingCharacters(in: .whitespaces).isEmpty ? "exercise" : name)") {
                        store.addExercise(name: name.trimmingCharacters(in: .whitespaces), target: target, symbol: symbol)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if !presets.isEmpty {
                    Section("Quick add") {
                        ForEach(presets) { p in
                            Button {
                                store.addExercise(name: p.name, target: p.target, symbol: p.symbol)
                                dismiss()
                            } label: {
                                HStack {
                                    Image(systemName: p.symbol).frame(width: 28)
                                    Text(p.name)
                                    Spacer()
                                    Text("\(p.target) / day").foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Add exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }
}

/// The Gymless website, for the links in Settings and Friends.
enum SiteLinks {
    static let home = URL(string: "https://gymless.colinfriedel.com")!
    static let privacy = URL(string: "https://gymless.colinfriedel.com/privacy")!
    static let support = URL(string: "https://gymless.colinfriedel.com/support")!
    static let email = URL(string: "mailto:gymless@colinfriedel.com")!

    static var version: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "?"
        let b = info?["CFBundleVersion"] as? String ?? "?"
        return "\(v) (\(b))"
    }
}
