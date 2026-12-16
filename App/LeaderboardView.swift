import SwiftUI

/// Top 100 for this week or all time. Shown as a tab inside Friends.
struct LeaderboardView: View {
    @Environment(TrainingStore.self) private var store
    @Environment(Friends.self) private var friends
    @State private var kind: BoardKind = .week
    @State private var entries: [LeaderboardEntry] = []
    @State private var loaded = false
    @State private var error: String?
    @State private var joining = false
    @State private var selected: LeaderboardEntry?
    @State private var reporting: FriendProfile?
    @State private var blocking: LeaderboardEntry?
    @State private var message: String?

    var body: some View {
        List {
            if !friends.onLeaderboard { joinCard }

            Section {
                Picker("Board", selection: $kind) {
                    ForEach(BoardKind.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }

            Section {
                if !loaded {
                    HStack { Spacer(); ProgressView(); Spacer() }
                } else if let error {
                    Text(error).foregroundStyle(.orange)
                } else if entries.isEmpty {
                    Text(kind == .week ? "No one's on the board this week yet." : "No one's on the board yet.")
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    Button { selected = entry } label: {
                        BoardRow(rank: index + 1, entry: entry, kind: kind, isMe: entry.id == friends.myProfileID)
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(entry.id == friends.myProfileID ? Theme.done.opacity(0.18) : nil)
                }
            } header: {
                if loaded && !entries.isEmpty { Text("Top \(Friends.boardLimit)") }
            } footer: {
                Text(kind == .week
                     ? "XP earned Monday to Sunday. Resets every Monday. XP scales with each person's goal, so it's fair whatever your targets."
                     : "Total XP since starting, including achievements.")
            }

            if friends.onLeaderboard, loaded, error == nil, let me = friends.myBoardEntry(store: store),
               !entries.contains(where: { $0.id == me.id }) {
                Section("You") {
                    BoardRow(rank: nil, entry: me, kind: kind, isMe: true)
                        .listRowBackground(Theme.done.opacity(0.18))
                }
            }
        }
        .refreshable { await load() }
        .task(id: kind) { await load() }
        .confirmationDialog(selected?.name ?? "", isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }),
                            titleVisibility: .visible, presenting: selected) { entry in
            actions(for: entry)
        }
        .sheet(item: $reporting) { profile in
            ReportSheet(profile: profile) { blocked in
                if blocked { entries.removeAll { $0.id == profile.id } }
            }
        }
        .confirmationDialog("Block \(blocking?.name ?? "")?", isPresented: Binding(get: { blocking != nil }, set: { if !$0 { blocking = nil } }),
                            titleVisibility: .visible, presenting: blocking) { entry in
            Button("Block", role: .destructive) {
                Task {
                    await friends.block(id: entry.id, name: entry.name)
                    entries.removeAll { $0.id == entry.id }
                }
            }
        } message: { _ in
            Text("They're hidden from your leaderboard and can't find or add you.")
        }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    private var joinCard: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Label("Join the leaderboard", systemImage: "trophy.fill").font(.headline).foregroundStyle(.yellow)
                Text("Show your name, username, level, streak and XP to everyone using Gymless. You can leave any time.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button {
                    joining = true
                    Task {
                        if let e = await friends.joinLeaderboard(store: store) { message = e }
                        joining = false
                        await load()
                    }
                } label: {
                    if joining { ProgressView() } else { Text("Join") }
                }
                .buttonStyle(.borderedProminent)
                .disabled(joining || friends.myUsername == nil)
                if friends.myUsername == nil {
                    Text("Pick a username first, from the Friends tab.").font(.caption).foregroundStyle(.orange)
                }
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder
    private func actions(for entry: LeaderboardEntry) -> some View {
        if entry.id != friends.myProfileID {
            let card = PersonCard(id: entry.id, name: entry.name, username: entry.username)
            switch friends.relation(to: entry.id) {
            case .none:
                Button("Add friend") { send(card) }
            case .incoming:
                Button("Accept friend request") { send(card) }
            default:
                EmptyView()
            }
            Button("Report…") { reporting = .stub(id: entry.id, name: entry.name, username: entry.username) }
            Button("Block", role: .destructive) { blocking = entry }
        } else {
            Button("Leave the leaderboard", role: .destructive) {
                Task {
                    await friends.leaveLeaderboard()
                    await load()
                }
            }
        }
    }

    private func send(_ card: PersonCard) {
        Task {
            if let e = await friends.sendRequest(to: card) { message = e }
            else { message = friends.relation(to: card.id) == .friend ? "You're now friends with \(card.name)." : "Friend request sent to \(card.name)." }
        }
    }

    private func load() async {
        // Your newest score first, so your own row is up to date.
        await friends.publishBoard(store: store)
        let (found, problem) = await friends.fetchBoard(kind, store: store)
        guard !Task.isCancelled else { return }
        entries = found
        error = problem
        loaded = true
    }
}

struct BoardRow: View {
    let rank: Int?
    let entry: LeaderboardEntry
    let kind: BoardKind
    let isMe: Bool

    var body: some View {
        HStack(spacing: 12) {
            rankView
            Avatar(name: entry.name, profileID: isMe ? "me" : entry.id, size: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(isMe ? "\(entry.name) (you)" : entry.name).font(.headline).lineLimit(1)
                HStack(spacing: 6) {
                    if let u = entry.username { Text("@\(u)").lineLimit(1) }
                    Text("Lv \(entry.level)")
                    if entry.streak > 0 {
                        HStack(spacing: 2) {
                            Image(systemName: "flame.fill")
                            Text("\(entry.streak)")
                        }
                        .foregroundStyle(.orange)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 0) {
                Text((kind == .week ? entry.weekXP : entry.totalXP).formatted())
                    .font(.headline).monospacedDigit()
                Text("XP").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }

    @ViewBuilder private var rankView: some View {
        Group {
            if let rank {
                switch rank {
                case 1: Image(systemName: "medal.fill").foregroundStyle(.yellow)
                case 2: Image(systemName: "medal.fill").foregroundStyle(Color(white: 0.75))
                case 3: Image(systemName: "medal.fill").foregroundStyle(.orange)
                default: Text("\(rank)").foregroundStyle(.secondary)
                }
            } else {
                Text("–").foregroundStyle(.secondary)
            }
        }
        .font(.subheadline.bold().monospacedDigit())
        .frame(width: 34)
    }
}
