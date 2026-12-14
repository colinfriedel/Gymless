import SwiftUI

struct EntrySheet: View {
    enum Mode: String, CaseIterable { case add = "Add reps", total = "Set today's total" }

    @Environment(TrainingStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let exercise: Exercise

    @State private var text = ""
    @State private var mode: Mode = .add
    @State private var movement = ""
    @State private var editing: LogEntry?
    @State private var editText = ""
    @FocusState private var focused: Bool

    private var number: Int? { Int(text) }
    private var total: Int { store.todayTotals[exercise.key, default: 0] }
    private var target: Int { store.todayTargets[exercise.key, default: 0] }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 14) {
                        Picker("Mode", selection: $mode) {
                            ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)

                        HStack(spacing: 10) {
                            stepButton("−1", -1)
                            TextField("0", text: $text)
                                .keyboardType(.numberPad)
                                .focused($focused)
                                .multilineTextAlignment(.center)
                                .font(.system(size: 56, weight: .bold, design: .rounded).monospacedDigit())
                                .frame(maxWidth: .infinity, minHeight: 72)
                                .onChange(of: text) { _, new in
                                    let digits = String(new.filter(\.isNumber).prefix(4))
                                    if digits != new { text = digits }
                                }
                            stepButton("+1", 1)
                            stepButton("+5", 5)
                        }

                        Text(preview)
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(exercise.color)
                            .contentTransition(.numericText())
                            .animation(.snappy, value: preview)

                        if exercise.movements.count > 1 {
                            Picker("Movement", selection: $movement) {
                                ForEach(exercise.movements, id: \.self) { Text($0).tag($0) }
                            }
                            .pickerStyle(.menu)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        Button(action: save) {
                            Text("Save")
                                .font(.title3.bold())
                                .frame(maxWidth: .infinity, minHeight: 60)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(exercise.color)
                        .disabled(number == nil)
                    }
                    .padding(.vertical, 6)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))

                Section("Today") {
                    let entries = store.entries(for: exercise.key)
                    if entries.isEmpty {
                        Text("No reps logged yet").foregroundStyle(.secondary)
                    }
                    ForEach(entries) { e in
                        Button {
                            editText = String(e.reps)
                            editing = e
                        } label: {
                            HStack {
                                Text(e.loggedAt.shortTime).foregroundStyle(.secondary).monospacedDigit()
                                Text(e.kind == .correction ? "Set total" : e.movement)
                                Spacer()
                                Text(e.reps >= 0 ? "+\(e.reps)" : "−\(abs(e.reps))")
                                    .font(.body.bold().monospacedDigit())
                            }
                            .foregroundStyle(.primary)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .swipeActions {
                            Button(role: .destructive) { store.delete(e) } label: { Label("Delete", systemImage: "trash") }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(exercise.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Save", action: save).bold().disabled(number == nil)
                }
            }
            .alert("Edit reps", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
                TextField("Reps", text: $editText).keyboardType(.numbersAndPunctuation)
                Button("Save") {
                    if let e = editing, let v = Int(editText) { store.update(e, reps: v) }
                    editing = nil
                }
                Button("Cancel", role: .cancel) { editing = nil }
            }
        }
        .onAppear {
            movement = store.lastMovement(for: exercise)
            focused = true
        }
    }

    private var preview: String {
        let n = number ?? 0
        let after = mode == .add ? total + n : n
        let extra = after - target
        let suffix = extra > 0 ? "  (+\(extra) extra)" : ""
        return "\(total) → \(max(0, after)) / \(target)\(suffix)"
    }

    private func stepButton(_ label: String, _ delta: Int) -> some View {
        Button {
            let v = max(0, (number ?? 0) + delta)
            text = v == 0 ? "" : String(v)
        } label: {
            Text(label)
                .font(.headline.monospacedDigit())
                .frame(width: 52, height: 60)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color(.tertiarySystemFill)))
        }
        .buttonStyle(.plain)
    }

    private func save() {
        guard let n = number else { return }
        let mv = movement.isEmpty ? exercise.name : movement
        switch mode {
        case .add: store.add(exercise, reps: n, movement: mv)
        case .total: store.setTotal(exercise, total: n, movement: mv)
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        dismiss()
    }
}
