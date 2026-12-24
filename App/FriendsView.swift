import PhotosUI
import SwiftUI

struct FriendsView: View {
    @Environment(TrainingStore.self) private var store
    @Environment(Friends.self) private var friends
    @State private var showAdd = false
    @State private var tab: FriendsTab = .friends

    enum FriendsTab: String, CaseIterable, Identifiable {
        case friends = "Friends", leaderboard = "Leaderboard"
        var id: String { rawValue }
    }
    @State private var showUsername = false
    @State private var showEditProfile = false
    @State private var showBlocked = false
    @State private var blocking: FriendProfile?
    @State private var confirmStop = false
    @State private var removing: FriendProfile?
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Group {
                if friends.sharing {
                    switch tab {
                    case .friends: list
                    case .leaderboard: LeaderboardView()
                    }
                } else {
                    FriendsSetupView()
                }
            }
            .navigationTitle("Friends")
            .navigationBarTitleDisplayMode(friends.sharing ? .inline : .large)
            .toolbar { if friends.sharing { toolbar } }
            .sheet(isPresented: $showAdd) { AddFriendsView() }
            .sheet(isPresented: $showUsername) { UsernameSheet() }
            .sheet(isPresented: $showEditProfile) { ProfileEditor() }
            .sheet(isPresented: $showBlocked) { BlockedListView() }
            .confirmationDialog("Block \(blocking?.name ?? "")?", isPresented: Binding(get: { blocking != nil }, set: { if !$0 { blocking = nil } }), titleVisibility: .visible) {
                Button("Block", role: .destructive) {
                    if let b = blocking { Task { await friends.block(b) } }
                }
            } message: {
                Text("They're removed from your friends, can't add you again, and you disappear from their list.")
            }
            .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            }
            .confirmationDialog("Delete your Friends account?", isPresented: $confirmStop, titleVisibility: .visible) {
                Button("Delete Friends account", role: .destructive) {
                    Task { if let e = await friends.deleteAccount() { message = "Couldn't delete your account. \(e)" } }
                }
            } message: {
                Text(DeleteAccountText.message)
            }
            .confirmationDialog("Remove \(removing?.name ?? "friend")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
                Button("Remove", role: .destructive) {
                    if let r = removing { friends.remove(r.id) }
                }
            } message: {
                Text("They'll disappear from your list, but can still see you. To stop that, block them instead.")
            }
        }
        .task(id: friends.sharing) {
            if friends.sharing { await friends.refresh() }
        }
        .onChange(of: friends.pendingRedeem) { _, code in
            if let code, friends.sharing { friends.pendingRedeem = nil; redeem(code) }
        }
    }

    private var list: some View {
        let me = Friends.makeProfile(id: friends.myProfileID ?? "me", name: friends.myName, username: friends.myUsername,
                                     titleChoice: friends.titleChoice, photoID: friends.myPhotoID, store: store)
        let people = friends.sortedProfiles
        return List {
            if friends.myUsername == nil {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Pick a username", systemImage: "at").font(.headline)
                        Text("Friends can now find you by username and send you a friend request.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Button("Choose username") { showUsername = true }.buttonStyle(.borderedProminent)
                    }
                    .padding(.vertical, 4)
                }
            }

            if !friends.incoming.isEmpty {
                Section("Friend requests") {
                    ForEach(friends.incoming) { card in
                        RequestRow(card: card) { error in message = error }
                    }
                }
            }

            Section {
                NavigationLink { FriendDetailView(profile: me, isMe: true) } label: { FriendRow(profile: me, isMe: true) }
                if friends.myPhotoID == nil {
                    Button("Add a profile photo", systemImage: "camera") { showEditProfile = true }
                        .font(.subheadline)
                }
            } header: {
                Text("You")
            }

            Section {
                if people.isEmpty && friends.missingIDs.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "person.2.fill").font(.largeTitle).foregroundStyle(Theme.done)
                        Text("Add your first friend").font(.headline)
                        Text("Search for their username or invite them. Once you're friends, you'll see each other's streaks, today's progress, records and achievements.")
                            .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        Button("Add friends", systemImage: "person.badge.plus") { showAdd = true }
                            .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
                ForEach(people) { p in
                    NavigationLink { FriendDetailView(profile: p, isMe: false) } label: { FriendRow(profile: p, isMe: false) }
                        .swipeActions {
                            Button("Remove", role: .destructive) { removing = p }
                            Button("Block") { blocking = p }.tint(.gray)
                        }
                }
                ForEach(Array(friends.missingIDs).sorted(), id: \.self) { id in
                    HStack {
                        Text("A friend stopped sharing").foregroundStyle(.secondary)
                        Spacer()
                        Button("Remove") { friends.remove(id) }.buttonStyle(.borderless)
                    }
                }
            } header: {
                if !people.isEmpty { Text("Friends") }
            } footer: {
                if let e = friends.lastError { Text(e).foregroundStyle(.orange) }
                else if !people.isEmpty { Text("Pull down to refresh. Friends' progress updates when they log reps.") }
            }
        }
        .refreshable { await friends.refresh() }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            Picker("Show", selection: $tab) {
                ForEach(FriendsTab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(width: 230)
        }
        ToolbarItem(placement: .topBarLeading) {
            Menu {
                Button("Edit profile", systemImage: "person.crop.circle") { showEditProfile = true }
                Button("Blocked people", systemImage: "hand.raised") { showBlocked = true }
                Button("Delete Friends account", systemImage: "trash", role: .destructive) { confirmStop = true }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button("Add friends", systemImage: "person.badge.plus") { showAdd = true }
        }
    }

    private func redeem(_ code: String) {
        Task {
            if let error = await friends.redeem(code) { message = error }
            else if friends.sharing { message = "Friend added! They'll see you too." }
        }
    }
}

// MARK: - Setup

struct FriendsSetupView: View {
    @Environment(TrainingStore.self) private var store
    @Environment(Friends.self) private var friends
    @State private var name = ""
    @State private var username = ""
    @State private var usernameOK = false
    @State private var findByName = false
    @State private var working = false
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: "person.2.circle.fill")
                    .font(.system(size: 72))
                    .foregroundStyle(Theme.done)
                    .padding(.top, 24)
                Text("Train with friends").font(.title.bold())
                Text("See each other's streaks, today's progress, records and achievements. Only people you accept as friends can see your progress.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Your name").font(.subheadline.bold())
                    TextField("What friends will see", text: $name)
                        .textContentType(.givenName)
                        .focused($focused)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.tile))
                    if !name.isEmpty, let problem = NameRules.nameProblem(name) {
                        Text(problem).font(.caption).foregroundStyle(.orange)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Username").font(.subheadline.bold())
                    UsernameField(text: $username, isOK: $usernameOK)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.tile))
                    Toggle("Let people find me by name", isOn: $findByName).font(.subheadline)
                    Text("Anyone can find you by your exact username. Turn this on to also show up when people search your name.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Label("Shared with friends: name, username, photo, streak, level, today's reps per exercise, achievements", systemImage: "eye")
                    Label("Not shared: your full history, times of each set, settings", systemImage: "lock")
                    Label("Uses your iCloud account. No sign-up needed.", systemImage: "icloud")
                    Label("Keep names and photos friendly. Offensive content or harassment isn't allowed; you can report or block anyone.", systemImage: "hand.raised")
                    Link(destination: SiteLinks.privacy) {
                        Label("Read the Privacy Policy", systemImage: "doc.text")
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

                if friends.phase == .noAccount {
                    Text("Sign in to iCloud in the Settings app to use Friends.")
                        .font(.footnote).foregroundStyle(.orange)
                } else if let e = error {
                    Text(e).font(.footnote).foregroundStyle(.orange)
                }
                if friends.pendingRedeem != nil {
                    Text("Set up your name to accept your friend's invite.")
                        .font(.footnote).foregroundStyle(Theme.done)
                }

                Button {
                    focused = false
                    working = true
                    Task {
                        error = await friends.startSharing(name: name, username: username, discoverable: findByName,
                                                           store: store)
                        working = false
                    }
                } label: {
                    Group {
                        if working { ProgressView() } else { Text("Agree and start sharing").bold() }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .disabled(NameRules.nameProblem(name) != nil || !usernameOK || working)
            }
            .padding(24)
        }
        .scrollDismissesKeyboard(.interactively)
        .task { await friends.checkAccount() }
    }
}

// MARK: - Invite

struct InviteSheet: View {
    @Environment(Friends.self) private var friends
    @Environment(\.dismiss) private var dismiss
    @State private var code: String?
    @State private var failed = false
    @State private var copied = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Text("Have your friend open Gymless, go to Friends and enter this code. You'll be added to each other's lists.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                if let code {
                    Text(code)
                        .font(.system(size: 48, weight: .heavy, design: .monospaced))
                        .tracking(6)
                        .textSelection(.enabled)
                    HStack {
                        ShareLink(item: shareText(code)) {
                            Label("Share", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        Button {
                            UIPasteboard.general.string = code
                            copied = true
                        } label: {
                            Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                    Text("Works for up to 10 friends for 30 days.").font(.footnote).foregroundStyle(.secondary)
                } else if failed {
                    Text(friends.lastError ?? "Couldn't create a code. Try again.").foregroundStyle(.orange)
                    Button("Try again") { Task { await load() } }
                } else {
                    ProgressView().padding()
                }
                Spacer()
            }
            .padding(24)
            .navigationTitle("Invite a friend")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { await load() }
        }
    }

    private func load() async {
        failed = false
        code = await friends.inviteCode()
        failed = code == nil
    }

    private func shareText(_ code: String) -> String { friends.inviteMessage(code: code) }
}

// MARK: - Rows and detail

struct Avatar: View {
    @Environment(Friends.self) private var friends
    let name: String
    var profileID: String?
    var size: CGFloat = 44

    var body: some View {
        if let photo = friends.photo(for: profileID) {
            Image(uiImage: photo)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
        } else {
            let initial = name.first.map { String($0).uppercased() } ?? "?"
            let index = name.unicodeScalars.reduce(0) { $0 + Int($1.value) } % Theme.palette.count
            Circle()
                .fill(Theme.palette[index].gradient)
                .frame(width: size, height: size)
                .overlay { Text(initial).font(.system(size: size * 0.45, weight: .bold)).foregroundStyle(.white) }
        }
    }
}

struct ProgressBar: View {
    let value: Double
    var color: Color = Theme.done
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.2))
                Capsule().fill(color).frame(width: max(value > 0 ? height : 0, geo.size.width * min(1, value)))
            }
        }
        .frame(height: height)
    }
}

extension FriendProfile {
    var statusText: String {
        if !isToday { return "Last active \(updatedAt.formatted(.relative(presentation: .named)))" }
        if !isTrainingDay {
            if let a = activities, !a.isEmpty { return "Rest day · " + a.joined(separator: ", ") }
            return "Rest day"
        }
        if cleared { return clearedAt.map { "Done at \($0.formatted(date: .omitted, time: .shortened))" } ?? "Done for today" }
        if repsDone == 0 { return "No reps yet today" }
        return "\(repsDone) / \(repsGoal) reps today"
    }

    var shownCompletion: Double { isToday && isTrainingDay ? completion : 0 }

    var canGetKudos: Bool { cleared && isToday }
}

/// The 👏 button on a friend who finished today. Shows how many people you know gave kudos.
struct KudosButton: View {
    @Environment(Friends.self) private var friends
    let profile: FriendProfile

    var body: some View {
        let gave = friends.gaveKudos(to: profile)
        let count = friends.kudosByFriend[profile.id]?.count ?? 0
        Button {
            Task { await friends.toggleKudos(for: profile) }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: gave ? "hands.clap.fill" : "hands.clap")
                if count > 0 { Text("\(count)").monospacedDigit() }
            }
            .font(.subheadline.bold())
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Capsule().fill(gave ? Color.orange.opacity(0.25) : Color.secondary.opacity(0.15)))
            .foregroundStyle(gave ? .orange : .primary)
        }
        .buttonStyle(.borderless)
        .sensoryFeedback(.success, trigger: gave) { _, new in new }
        .accessibilityLabel(gave ? "Take back kudos" : "Give kudos")
    }
}

struct FriendRow: View {
    @Environment(Friends.self) private var friends
    let profile: FriendProfile
    let isMe: Bool

    var body: some View {
        HStack(spacing: 12) {
            Avatar(name: profile.name, profileID: profile.id)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(isMe ? "\(profile.name) (you)" : profile.name).font(.headline).lineLimit(1)
                        if let title = profile.title {
                            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.yellow).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                    Label("\(profile.streak)", systemImage: "flame.fill")
                        .labelStyle(.titleAndIcon)
                        .font(.subheadline.bold())
                        .foregroundStyle(profile.streak > 0 ? .orange : .secondary)
                    Text("Lv \(profile.level)")
                        .font(.caption.bold())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Theme.done.opacity(0.2)))
                }
                ProgressBar(value: profile.shownCompletion)
                HStack(spacing: 4) {
                    if profile.canGetKudos { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.done) }
                    Text(profile.statusText)
                    Spacer(minLength: 4)
                    if isMe {
                        if !friends.kudosReceived.isEmpty {
                            Label("\(friends.kudosReceived.count)", systemImage: "hands.clap.fill")
                                .foregroundStyle(.orange).font(.caption.bold())
                        }
                    } else if profile.canGetKudos {
                        KudosButton(profile: profile)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

struct FriendDetailView: View {
    @Environment(Friends.self) private var friends
    @Environment(\.dismiss) private var dismiss
    let profile: FriendProfile
    let isMe: Bool
    @State private var showReport = false
    @State private var confirmBlock = false
    @State private var confirmRemove = false

    var body: some View {
        List {
            Section {
                VStack(spacing: 8) {
                    Avatar(name: profile.name, profileID: profile.id, size: 96)
                    Text(profile.name).font(.title2.bold())
                    if let u = profile.username {
                        Text("@\(u)").font(.subheadline).foregroundStyle(.secondary)
                    }
                    if let title = profile.title {
                        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.yellow)
                    }
                    if !isMe {
                        Text("Updated \(profile.updatedAt.formatted(.relative(presentation: .named)))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }

            Section {
                HStack {
                    stat("\(profile.streak)", "Streak", "flame.fill", .orange)
                    stat("\(profile.longestStreak)", "Best", "trophy.fill", .yellow)
                    stat("\(profile.level)", "Level", "star.fill", Theme.done)
                    stat("\(profile.daysCleared)", "Days done", "checkmark.seal.fill", .blue)
                }
            }

            Section("Today") {
                if !profile.isToday {
                    Text("No activity today yet").foregroundStyle(.secondary)
                } else if !profile.isTrainingDay {
                    Label("Rest day", systemImage: "bed.double.fill").foregroundStyle(.secondary)
                    ForEach(profile.activities ?? [], id: \.self) { a in
                        Label(a, systemImage: "leaf.fill").foregroundStyle(Theme.done)
                    }
                } else {
                    ForEach(profile.exercises, id: \.self) { e in
                        let color = Theme.color(e.colorIndex)
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Label(e.name, systemImage: e.symbol).foregroundStyle(color)
                                Spacer()
                                Text("\(e.total) / \(e.target)").monospacedDigit()
                                    .foregroundStyle(e.total >= e.target ? Theme.done : .primary)
                            }
                            ProgressBar(value: e.target > 0 ? Double(e.total) / Double(e.target) : 0,
                                        color: e.total >= e.target ? Theme.done : color, height: 6)
                        }
                        .padding(.vertical, 2)
                    }
                    if profile.cleared {
                        HStack {
                            Label(profile.statusText, systemImage: "checkmark.circle.fill").foregroundStyle(Theme.done)
                            Spacer()
                            if !isMe { KudosButton(profile: profile) }
                        }
                    }
                }
            }

            if isMe {
                Section("Kudos today") {
                    let names = friends.profiles.filter { friends.kudosReceived.contains($0.id) }.map(\.name).sorted()
                    if names.isEmpty {
                        Text(profile.cleared ? "No kudos yet. Friends can give kudos once you finish." : "Finish today's goal and friends can give you kudos.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(names, id: \.self) { Label($0, systemImage: "hands.clap.fill").foregroundStyle(.orange) }
                    }
                }
            } else if profile.canGetKudos {
                let givers = kudosNames
                if !givers.isEmpty {
                    Section("Kudos") {
                        Text(givers.joined(separator: ", ")).foregroundStyle(.secondary)
                    }
                }
            }

            Section("Records") {
                RecordsGrid(records: profile.records, daysCleared: profile.daysCleared,
                            longestStreak: profile.longestStreak, totalXP: profile.totalXP, level: profile.level)
                    .padding(.vertical, 4)
            }

            Section {
                if profile.achievements.isEmpty {
                    Text("No achievements yet").foregroundStyle(.secondary)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 10)], spacing: 10) {
                        ForEach(profile.achievements.reversed(), id: \.self) { b in
                            VStack(spacing: 6) {
                                Image(systemName: b.symbol).font(.title2).foregroundStyle(.yellow)
                                Text(b.title).font(.caption2).multilineTextAlignment(.center)
                                    .lineLimit(3, reservesSpace: true)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10).padding(.horizontal, 4)
                            .background(RoundedRectangle(cornerRadius: 14).fill(Color.yellow.opacity(0.12)))
                        }
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                Text("Achievements · \(profile.achievements.count) of \(profile.achievementTotal)")
            }

        }
        .navigationTitle(isMe ? "You" : profile.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !isMe {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Report…", systemImage: "exclamationmark.bubble") { showReport = true }
                        Button("Block", systemImage: "hand.raised", role: .destructive) { confirmBlock = true }
                        Button("Remove friend", systemImage: "person.badge.minus", role: .destructive) { confirmRemove = true }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        }
        .sheet(isPresented: $showReport) {
            ReportSheet(profile: profile) { blocked in if blocked { dismiss() } }
        }
        .confirmationDialog("Block \(profile.name)?", isPresented: $confirmBlock, titleVisibility: .visible) {
            Button("Block", role: .destructive) {
                Task { await friends.block(profile) }
                dismiss()
            }
        } message: {
            Text("They're removed from your friends, can't add you again, and you disappear from their list.")
        }
        .confirmationDialog("Remove \(profile.name)?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                friends.remove(profile.id)
                dismiss()
            }
        } message: {
            Text("They'll disappear from your list, but can still see you. To stop that, block them instead.")
        }
    }

    /// Names of people you know who gave this friend kudos today.
    private var kudosNames: [String] {
        let givers = friends.kudosByFriend[profile.id] ?? []
        var names = friends.profiles.filter { givers.contains($0.id) }.map(\.name).sorted()
        if let me = friends.myProfileID, givers.contains(me) { names.insert("You", at: 0) }
        return names
    }

    private func stat(_ value: String, _ label: String, _ symbol: String, _ color: Color) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).foregroundStyle(color)
            Text(value).font(.title3.bold()).monospacedDigit()
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Profile editor

struct ProfileEditor: View {
    @Environment(TrainingStore.self) private var store
    @Environment(Friends.self) private var friends
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var pickedItem: PhotosPickerItem?
    @State private var photoError = false
    @State private var showUsername = false

    var body: some View {
        let level = store.progress.level
        let shown = GoalEngine.displayTitle(chosen: friends.titleChoice, level: level)
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 12) {
                        Avatar(name: name.isEmpty ? friends.myName : name, profileID: "me", size: 110)
                        HStack(spacing: 16) {
                            PhotosPicker(selection: $pickedItem, matching: .images) {
                                Label(friends.myPhotoID == nil ? "Add photo" : "Change photo", systemImage: "photo")
                            }
                            if friends.myPhotoID != nil {
                                Button("Remove", role: .destructive) { friends.removePhoto() }
                            }
                        }
                        .buttonStyle(.borderless)
                        if photoError { Text("Couldn't use that photo.").font(.caption).foregroundStyle(.orange) }
                    }
                    .frame(maxWidth: .infinity)
                }
                .listRowBackground(Color.clear)

                Section {
                    TextField("Name", text: $name)
                } header: {
                    Text("Name")
                } footer: {
                    if let problem = NameRules.nameProblem(name) { Text(problem).foregroundStyle(.orange) }
                }

                Section {
                    Button { showUsername = true } label: {
                        HStack {
                            Text("Username").foregroundStyle(Color.primary)
                            Spacer()
                            Text(friends.myUsername.map { "@\($0)" } ?? "Choose").foregroundStyle(.secondary)
                        }
                    }
                    Toggle("Let people find me by name", isOn: Binding(
                        get: { friends.discoverable },
                        set: { friends.discoverable = $0; Task { await friends.updateHandle() } }))
                    Toggle("Show me on the leaderboard", isOn: Binding(
                        get: { friends.onLeaderboard },
                        set: { on in
                            Task {
                                if on { _ = await friends.joinLeaderboard(store: store) }
                                else { await friends.leaveLeaderboard() }
                            }
                        }))
                    .disabled(friends.myUsername == nil)
                } footer: {
                    Text("Anyone can find you by your exact username. Turn on name search to also show up when people search your name. The leaderboard shows your name, username, level, streak and XP to everyone.")
                }

                Section {
                    ForEach(GoalEngine.levelTitles) { t in
                        let unlocked = t.level <= level
                        Button {
                            friends.titleChoice = t.title
                        } label: {
                            HStack {
                                Text(t.title).foregroundStyle(unlocked ? Color.primary : Color.secondary)
                                Spacer()
                                if !unlocked {
                                    Label("Lv \(t.level)", systemImage: "lock.fill").font(.caption).foregroundStyle(.secondary)
                                } else if t.title == shown {
                                    Image(systemName: "checkmark").foregroundStyle(Theme.done).bold()
                                } else {
                                    Text("Lv \(t.level)").font(.caption).foregroundStyle(Color.secondary)
                                }
                            }
                        }
                        .disabled(!unlocked)
                    }
                } header: {
                    Text("Title")
                } footer: {
                    if let next = GoalEngine.nextTitleLevel(after: level) {
                        Text("Shown under your name. You're level \(level); the next title unlocks at level \(next).")
                    } else {
                        Text("Shown under your name. You've unlocked every title.")
                    }
                }
            }
            .navigationTitle("Edit profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        let renamed = NameRules.nameProblem(n) == nil && n != friends.myName
                        if renamed { friends.myName = n }
                        Task {
                            if renamed { await friends.updateHandle() }
                            await friends.publishNow(store: store)
                        }
                        dismiss()
                    }
                }
            }
            .onAppear { name = friends.myName }
            .sheet(isPresented: $showUsername) { UsernameSheet() }
            .onChange(of: pickedItem) { _, item in
                guard let item else { return }
                Task {
                    let data = try? await item.loadTransferable(type: Data.self)
                    photoError = !(data.map { friends.setPhoto($0) } ?? false)
                    pickedItem = nil
                }
            }
        }
    }
}

// MARK: - Report / blocked

struct ReportSheet: View {
    @Environment(Friends.self) private var friends
    @Environment(\.dismiss) private var dismiss
    let profile: FriendProfile
    /// Called after sending, with whether they were also blocked.
    let onDone: (Bool) -> Void
    @State private var reason: Friends.ReportReason?
    @State private var alsoBlock = true
    @State private var sending = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(Friends.ReportReason.allCases) { r in
                        Button {
                            reason = r
                        } label: {
                            HStack {
                                Text(r.rawValue).foregroundStyle(Color.primary)
                                Spacer()
                                if reason == r { Image(systemName: "checkmark").foregroundStyle(Theme.done).bold() }
                            }
                        }
                    }
                } header: {
                    Text("What's wrong?")
                } footer: {
                    Text("Reports go to the Gymless developer, who can remove content and accounts. \(profile.name) isn't told who reported them.")
                }
                Section {
                    Toggle("Also block \(profile.name)", isOn: $alsoBlock)
                }
                if let error {
                    Text(error).foregroundStyle(.orange)
                }
            }
            .navigationTitle("Report \(profile.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") { send() }.disabled(reason == nil || sending)
                }
            }
        }
    }

    private func send() {
        guard let reason else { return }
        sending = true
        Task {
            error = await friends.report(profile, reason: reason)
            sending = false
            guard error == nil else { return }
            if alsoBlock { await friends.block(profile) }
            dismiss()
            onDone(alsoBlock)
        }
    }
}

struct BlockedListView: View {
    @Environment(Friends.self) private var friends
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if friends.blocked.isEmpty {
                    Text("You haven't blocked anyone.").foregroundStyle(.secondary)
                }
                ForEach(friends.blocked.sorted { $0.value < $1.value }, id: \.key) { id, name in
                    HStack {
                        Text(name)
                        Spacer()
                        Button("Unblock") { Task { await friends.unblock(id) } }.buttonStyle(.borderless)
                    }
                }
            }
            .navigationTitle("Blocked people")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
