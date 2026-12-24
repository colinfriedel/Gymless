import CloudKit
import Foundation
import Observation
import UIKit

/// What a person shares with their friends. Stored as JSON in one CloudKit field so new fields need no schema change.
struct FriendProfile: Codable, Identifiable, Equatable {
    struct ExerciseLine: Codable, Equatable, Hashable {
        var name: String
        var symbol: String
        var colorIndex: Int
        var total: Int
        var target: Int
    }

    /// All-time numbers for one exercise.
    struct RecordLine: Codable, Equatable, Hashable {
        var name: String
        var symbol: String
        var colorIndex: Int
        var lifetime: Int
        var bestSet: Int
    }

    struct Badge: Codable, Equatable, Hashable {
        var id: String
        var title: String
        var symbol: String
    }

    var id: String
    var name: String
    var streak: Int
    var longestStreak: Int
    var level: Int
    var totalXP: Int
    var daysCleared: Int
    /// The sharer's own calendar day, "yyyy-MM-dd".
    var dayKey: String
    var isTrainingDay: Bool
    var completion: Double
    var cleared: Bool
    var clearedAt: Date?
    var exercises: [ExerciseLine]
    /// Unlocked achievements, oldest first.
    var achievements: [Badge]
    var achievementTotal: Int
    var updatedAt: Date
    /// Level title shown under the name. Optional so profiles from older builds still decode.
    var title: String?
    /// Changes whenever the photo changes, so friends only download it again when it's new.
    var photoID: String?
    /// Rest-day activities today, e.g. "Run 3 mi". Optional so older profiles still decode.
    var activities: [String]?
    /// Username without the @. Optional so older profiles still decode.
    var username: String?
    /// Lifetime reps and best set per exercise. Optional so older profiles still decode.
    var records: [RecordLine]?

    static func dayKey(for date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    /// True if this snapshot is from the viewer's current day. The 3-hour grace matches the app's 3 AM day end.
    var isToday: Bool {
        dayKey == Self.dayKey(for: .now) || dayKey == Self.dayKey(for: .now.addingTimeInterval(-3 * 3600))
    }

    var repsDone: Int { exercises.reduce(0) { $0 + min($1.total, $1.target) } }
    var repsGoal: Int { exercises.reduce(0) { $0 + $1.target } }
}

/// Friends: a public CloudKit profile per person, plus invite codes to connect.
///
/// Records (all in the public database, all fetched by ID, so no query indexes are needed):
/// - `Profile` "profile-<user>": `payload` = FriendProfile JSON. Only its creator can change it.
/// - `Invite` "invite-<CODE>": `owner` = profile ID of whoever made the code.
/// - `Accept` "accept-<CODE>-<n>", n in 1...10: `profile` = profile ID of a friend who redeemed the code.
/// - `Kudos` "kudos-<to>-<day>-<from>": `from` = giver's profile ID. Exists = kudos given; deleting takes it back.
/// - `Block` "block-<from>-<to>": `from`. The blocked person's app checks for it and drops the blocker.
/// - `Report` "report-<uuid>": `reporter`, `reported`, `reason`, `name`. Reviewed by the developer in the CloudKit Console.
/// - `Handle` "handle-<username>": `owner`, `username`, `name`, `nameKey`. The record name makes usernames unique.
///   `nameKey` is set only for people who let others find them by name. Index: `nameKey` queryable.
/// - `Request` "request-<from>-<to>": `from`, `to`, `fromName`, `fromUsername`. Index: `to` queryable.
/// - `Reply` "reply-<from>-<to>": the person who accepted (`from`) tells the requester (`to`). `fromName`. Index: `to` queryable.
/// - `Board` "board-<user>": leaderboard score for people who opt in. `owner`, `name`, `username`, `level`, `streak`,
///   `totalXP`, `weekXP`, `weekKey`. Indexes: `totalXP` queryable + sortable, `weekXP` sortable, `weekKey` queryable.
/// - `Ban` "ban-<user>": created by the developer in the CloudKit Console to hide someone from the leaderboard and search.
/// The profile photo is the `photo` asset field on `Profile`.
/// Search and requests use queries, so `Handle`, `Request` and `Reply` also need `recordName` queryable.
@MainActor
@Observable
final class Friends {
    enum Phase: Equatable { case unknown, noAccount, ready }

    static let containerID = "iCloud.com.colinfriedel.StayFit"
    static let codeLifetime: TimeInterval = 30 * 86_400
    static let slots = 1...10
    private static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")

    private(set) var phase: Phase = .unknown
    private(set) var profiles: [FriendProfile] = []
    private(set) var friendIDs: [String] = []
    private(set) var missingIDs: Set<String> = []
    private(set) var isRefreshing = false
    var lastError: String?
    private(set) var myProfileID: String?
    private(set) var lastPublished: FriendProfile?
    /// A code from a tapped link, waiting until sharing is set up.
    var pendingRedeem: String?

    /// Giver profile IDs of kudos you received today.
    private(set) var kudosReceived: Set<String> = []
    /// Friend profile ID → givers (you and your friends) of kudos on their current day.
    private(set) var kudosByFriend: [String: Set<String>] = [:]
    /// Names of friends whose kudos haven't been announced yet.
    var newKudosNames: [String] = []
    /// Bumped when any photo changes, so avatars reload.
    private(set) var photoRevision = 0

    /// The level title you picked, or nil to show the newest one you've unlocked.
    var titleChoice: String? {
        didSet { defaults.set(titleChoice, forKey: Keys.title) }
    }

    private(set) var myPhotoID: String? {
        didSet { defaults.set(myPhotoID, forKey: Keys.photoID) }
    }

    private var uploadedPhotoID: String? {
        didSet { defaults.set(uploadedPhotoID, forKey: Keys.uploadedPhotoID) }
    }

    private var friendPhotoIDs: [String: String] {
        didSet { defaults.set(friendPhotoIDs, forKey: Keys.friendPhotos) }
    }

    private var seenKudos: Set<String> {
        didSet { defaults.set(Array(seenKudos), forKey: Keys.seenKudos) }
    }

    /// People you blocked: profile ID → name at the time.
    private(set) var blocked: [String: String] {
        didSet { defaults.set(blocked, forKey: Keys.blocked) }
    }

    var myName: String {
        didSet { defaults.set(myName, forKey: Keys.name) }
    }

    private(set) var sharing: Bool {
        didSet { defaults.set(sharing, forKey: Keys.sharing) }
    }

    private var pendingCodes: [String: Date] {
        didSet { defaults.set(pendingCodes, forKey: Keys.pending) }
    }

    /// Your username without the @, once you've claimed one.
    var myUsername: String? {
        didSet { defaults.set(myUsername, forKey: Keys.username) }
    }

    /// Whether people can find you by searching your name (they can always find you by exact username).
    var discoverable: Bool {
        didSet { defaults.set(discoverable, forKey: Keys.discoverable) }
    }

    /// Friend requests waiting for your answer.
    var incoming: [PersonCard] = []

    /// Requests you sent that haven't been answered: profile ID → who.
    var outgoing: [String: PersonCard] {
        didSet { Self.save(outgoing, Keys.outgoing) }
    }

    /// Requests you declined, so they don't come back.
    var declined: Set<String> {
        didSet { defaults.set(Array(declined), forKey: Keys.declined) }
    }

    /// Names of records you created (kudos, requests, blocks…), so deleting your account can remove them all.
    var createdRecords: Set<String> {
        didSet { defaults.set(Array(createdRecords), forKey: Keys.created) }
    }

    /// Names of people whose requests or replies are new since last time, for the in-app banner.
    var newRequestNames: [String] = []

    /// Whether you've chosen to appear on the global leaderboard.
    var onLeaderboard: Bool {
        didSet { defaults.set(onLeaderboard, forKey: Keys.onLeaderboard) }
    }

    /// The last score uploaded, so unchanged scores aren't sent again.
    var lastBoard: LeaderboardEntry? {
        didSet { Self.save(lastBoard, Keys.lastBoard) }
    }

    var newAcceptedNames: [String] = []
    var subscribed = false

    let defaults = UserDefaults.standard
    let container = CKContainer(identifier: Friends.containerID)
    var db: CKDatabase { container.publicCloudDatabase }
    private var publishTask: Task<Void, Never>?

    private enum Keys {
        static let name = "friends.name"
        static let sharing = "friends.sharing"
        static let ids = "friends.ids"
        static let pending = "friends.pendingCodes"
        static let cache = "friends.cache"
        static let me = "friends.myProfileID"
        static let published = "friends.lastPublished"
        static let title = "friends.title"
        static let photoID = "friends.photoID"
        static let uploadedPhotoID = "friends.uploadedPhotoID"
        static let friendPhotos = "friends.friendPhotoIDs"
        static let seenKudos = "friends.seenKudos"
        static let blocked = "friends.blocked"
        static let username = "friends.username"
        static let discoverable = "friends.discoverable"
        static let outgoing = "friends.outgoing"
        static let declined = "friends.declined"
        static let created = "friends.createdRecords"
        static let onLeaderboard = "friends.onLeaderboard"
        static let lastBoard = "friends.lastBoard"
    }

    static func save<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: key) }
    }

    static func load<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    /// Screenshot mode: a made-up friends list, and nothing goes to iCloud.
    private(set) var demo = false

    init() {
        #if DEBUG
        if DemoData.isOn {
            DemoData.writeFriendDefaults()
            demo = true
            phase = .ready
            kudosByFriend = DemoData.kudosByFriend
            kudosReceived = DemoData.kudosReceived
        }
        #endif
        myName = defaults.string(forKey: Keys.name) ?? ""
        sharing = defaults.bool(forKey: Keys.sharing)
        friendIDs = defaults.stringArray(forKey: Keys.ids) ?? []
        pendingCodes = (defaults.dictionary(forKey: Keys.pending) as? [String: Date]) ?? [:]
        myProfileID = defaults.string(forKey: Keys.me)
        titleChoice = defaults.string(forKey: Keys.title)
        myPhotoID = defaults.string(forKey: Keys.photoID)
        uploadedPhotoID = defaults.string(forKey: Keys.uploadedPhotoID)
        friendPhotoIDs = (defaults.dictionary(forKey: Keys.friendPhotos) as? [String: String]) ?? [:]
        seenKudos = Set(defaults.stringArray(forKey: Keys.seenKudos) ?? [])
        blocked = (defaults.dictionary(forKey: Keys.blocked) as? [String: String]) ?? [:]
        myUsername = defaults.string(forKey: Keys.username)
        discoverable = defaults.bool(forKey: Keys.discoverable)
        outgoing = Self.load([String: PersonCard].self, Keys.outgoing) ?? [:]
        declined = Set(defaults.stringArray(forKey: Keys.declined) ?? [])
        createdRecords = Set(defaults.stringArray(forKey: Keys.created) ?? [])
        onLeaderboard = defaults.bool(forKey: Keys.onLeaderboard)
        lastBoard = Self.load(LeaderboardEntry.self, Keys.lastBoard)
        #if DEBUG
        if demo { incoming = DemoData.incomingRequests }
        #endif
        if let data = defaults.data(forKey: Keys.cache),
           let cached = try? JSONDecoder().decode([FriendProfile].self, from: data) {
            profiles = cached
        }
        if let data = defaults.data(forKey: Keys.published) {
            lastPublished = try? JSONDecoder().decode(FriendProfile.self, from: data)
        }
    }

    /// The code being handed out now, if one is still valid.
    var activeCode: String? {
        pendingCodes.filter { Date.now.timeIntervalSince($0.value) < Self.codeLifetime }
            .max { $0.value < $1.value }?.key
    }

    var sortedProfiles: [FriendProfile] {
        let byID = Dictionary(profiles.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return friendIDs.compactMap { byID[$0] }.sorted {
            let a = ($0.isToday ? $0.completion : 0), b = ($1.isToday ? $1.completion : 0)
            return a != b ? a > b : $0.streak > $1.streak
        }
    }

    // MARK: - Account

    @discardableResult
    func checkAccount() async -> Bool {
        if demo { return true }
        do {
            let status = try await container.accountStatus()
            guard status == .available else {
                phase = .noAccount
                return false
            }
            if myProfileID == nil {
                let user = try await container.userRecordID()
                let id = "profile-" + user.recordName.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
                myProfileID = id
                defaults.set(id, forKey: Keys.me)
            }
            phase = .ready
            return true
        } catch {
            lastError = Self.describe(error)
            return false
        }
    }

    // MARK: - Setup / sharing

    /// Claims the username, then publishes your profile. Returns an error message, or nil on success.
    func startSharing(name: String, username: String, discoverable: Bool, store: TrainingStore) async -> String? {
        if let problem = NameRules.nameProblem(name) { return problem }
        guard await checkAccount() else {
            return phase == .noAccount ? "Sign in to iCloud in the Settings app to use Friends." : lastError
        }
        myName = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(NameRules.nameMaxLength))
        self.discoverable = discoverable
        if let error = await claimUsername(username) { return error }
        sharing = true
        await publishNow(store: store)
        await ensureSubscriptions()
        // Friend requests arrive as notifications.
        if await Reminders.requestPermission() { UIApplication.shared.registerForRemoteNotifications() }
        if let code = pendingRedeem {
            pendingRedeem = nil
            _ = await redeem(code)
        }
        return lastError
    }

    /// Deletes your Friends account: profile, photo, username, requests, kudos and blocks you created,
    /// and your notification subscriptions. Reports you sent are kept for moderation.
    /// Returns an error message if iCloud couldn't be reached; nothing local is cleared then.
    func deleteAccount() async -> String? {
        publishTask?.cancel()
        if !demo, let me = myProfileID {
            var names = Set(createdRecords)
            names.insert(me)
            if let u = myUsername { names.insert(Self.handleName(u)) }
            names.insert(Self.boardName(me))
            for id in outgoing.keys { names.insert(Self.requestName(from: me, to: id)) }
            for code in pendingCodes.keys { names.insert("invite-\(code)") }
            let ids = names.map { CKRecord.ID(recordName: $0) }
            do {
                for start in stride(from: 0, to: ids.count, by: 300) {
                    let batch = Array(ids[start..<min(start + 300, ids.count)])
                    let (_, deleted) = try await db.modifyRecords(saving: [], deleting: batch, atomically: false)
                    for case .failure(let error) in deleted.values {
                        // Already gone is fine; anything else means try again later.
                        if (error as? CKError)?.code != .unknownItem { throw error }
                    }
                }
                _ = try? await db.modifySubscriptions(saving: [], deleting: Self.subscriptionIDs)
            } catch {
                return Self.describe(error)
            }
        }
        sharing = false
        friendIDs = []
        profiles = []
        pendingCodes = [:]
        lastPublished = nil
        uploadedPhotoID = nil
        kudosReceived = []
        kudosByFriend = [:]
        myUsername = nil
        discoverable = false
        incoming = []
        outgoing = [:]
        declined = []
        createdRecords = []
        onLeaderboard = false
        lastBoard = nil
        subscribed = false
        lastError = nil
        defaults.removeObject(forKey: Keys.published)
        saveLocal()
        return nil
    }

    // MARK: - Publishing

    /// Publishes a few seconds after the last change, so a burst of edits costs one upload.
    func schedulePublish(store: TrainingStore) {
        guard sharing, !demo else { return }
        publishTask?.cancel()
        publishTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            await self?.publishNow(store: store)
        }
    }

    func publishNow(store: TrainingStore) async {
        guard sharing, !demo else { return }
        if myProfileID == nil { await checkAccount() }
        guard let me = myProfileID else { return }
        let profile = Self.makeProfile(id: me, name: myName, username: myUsername, titleChoice: titleChoice,
                                       photoID: myPhotoID, store: store)
        if var old = lastPublished {
            // Skip the upload if nothing friends can see has changed (the timestamp alone doesn't count).
            old.updatedAt = profile.updatedAt
            if old == profile { return }
        }
        guard let json = try? JSONEncoder().encode(profile) else { return }
        let record = CKRecord(recordType: "Profile", recordID: CKRecord.ID(recordName: me))
        record["payload"] = String(decoding: json, as: UTF8.self)
        // Only send the photo when it changed; .changedKeys leaves the stored photo alone otherwise.
        let photoChanged = myPhotoID != uploadedPhotoID
        if photoChanged {
            record["photo"] = myPhotoID != nil ? CKAsset(fileURL: ProfilePhotos.myURL) : nil
        }
        do {
            let (saved, _) = try await db.modifyRecords(saving: [record], deleting: [], savePolicy: .changedKeys)
            if case .failure(let error)? = saved.values.first { throw error }
            if photoChanged { uploadedPhotoID = myPhotoID }
            lastPublished = profile
            defaults.set(json, forKey: Keys.published)
            lastError = nil
            await publishBoard(store: store)
        } catch {
            lastError = Self.describe(error)
        }
    }

    static func makeProfile(id: String, name: String, username: String?, titleChoice: String?, photoID: String?,
                            store: TrainingStore) -> FriendProfile {
        let totals = store.todayTotals
        let targets = store.todayTargets
        let exercises = store.isTrainingDay ? store.todayExercises.map {
            FriendProfile.ExerciseLine(name: $0.name, symbol: $0.symbol, colorIndex: $0.colorIndex,
                                       total: totals[$0.key, default: 0], target: targets[$0.key, default: 0])
        } : []
        let all = Dictionary(store.milestones.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let badges = store.progress.unlockedMilestones.compactMap { id in
            all[id].map { FriendProfile.Badge(id: $0.id, title: $0.title, symbol: $0.symbol) }
        }
        let p = store.progress
        return FriendProfile(
            id: id, name: name, streak: p.streak, longestStreak: p.longestStreak, level: p.level,
            totalXP: p.totalXP, daysCleared: p.daysCleared, dayKey: FriendProfile.dayKey(for: store.today),
            isTrainingDay: store.isTrainingDay,
            completion: store.isTrainingDay ? GoalEngine.completion(totals: totals, targets: targets) : 0,
            cleared: store.todayRecord?.status == .cleared, clearedAt: store.todayRecord?.clearedAt,
            exercises: exercises, achievements: badges, achievementTotal: all.count, updatedAt: .now,
            title: GoalEngine.displayTitle(chosen: titleChoice, level: p.level), photoID: photoID,
            activities: store.isTrainingDay ? nil
                : ActivityKind.allCases.compactMap { k in
                    store.todayActivityAmounts[k].map { "\(k.name) \(ActivityFormat.amount($0, k, short: true))" }
                },
            username: username, records: recordLines(store: store))
    }

    /// Current exercises, plus removed ones that have reps logged.
    static func recordLines(store: TrainingStore) -> [FriendProfile.RecordLine] {
        let lifetime = store.progress.lifetime, best = store.progress.bestEntry
        return store.allExercises.filter { $0.isActive || lifetime[$0.key, default: 0] > 0 }.map {
            FriendProfile.RecordLine(name: $0.name, symbol: $0.symbol, colorIndex: $0.colorIndex,
                                     lifetime: lifetime[$0.key, default: 0], bestSet: best[$0.key, default: 0])
        }
    }

    // MARK: - Photo

    /// Crops to a square, shrinks to 320 px and saves as JPEG. Call publishNow afterwards.
    func setPhoto(_ data: Data) -> Bool {
        guard let image = UIImage(data: data), let jpeg = ProfilePhotos.squareJPEG(image) else { return false }
        guard ProfilePhotos.write(jpeg, to: ProfilePhotos.myURL) else { return false }
        myPhotoID = UUID().uuidString
        photoRevision += 1
        return true
    }

    func removePhoto() {
        try? FileManager.default.removeItem(at: ProfilePhotos.myURL)
        ProfilePhotos.forget(ProfilePhotos.myURL)
        myPhotoID = nil
        photoRevision += 1
    }

    /// Your photo, or a friend's. Reading photoRevision makes views refresh when photos change.
    func photo(for profileID: String?) -> UIImage? {
        _ = photoRevision
        guard let profileID else { return nil }
        if profileID == myProfileID || profileID == "me" {
            return myPhotoID == nil ? nil : ProfilePhotos.load(ProfilePhotos.myURL)
        }
        return friendPhotoIDs[profileID] == nil ? nil : ProfilePhotos.load(ProfilePhotos.friendURL(profileID))
    }

    /// Downloads photos that are new since last time, and drops photos friends removed.
    private func syncPhotos(_ fresh: [FriendProfile]) async {
        var changed = false
        var needed: [CKRecord.ID] = []
        for p in fresh where friendPhotoIDs[p.id] != p.photoID {
            if p.photoID == nil {
                try? FileManager.default.removeItem(at: ProfilePhotos.friendURL(p.id))
                ProfilePhotos.forget(ProfilePhotos.friendURL(p.id))
                friendPhotoIDs[p.id] = nil
                changed = true
            } else {
                needed.append(CKRecord.ID(recordName: p.id))
            }
        }
        if !needed.isEmpty, let results = try? await db.records(for: needed, desiredKeys: ["photo"]) {
            for (id, result) in results {
                guard case .success(let record) = result,
                      let url = (record["photo"] as? CKAsset)?.fileURL,
                      let data = try? Data(contentsOf: url),
                      let p = fresh.first(where: { $0.id == id.recordName }) else { continue }
                let dest = ProfilePhotos.friendURL(p.id)
                if ProfilePhotos.write(data, to: dest) {
                    friendPhotoIDs[p.id] = p.photoID
                    changed = true
                }
            }
        }
        if changed { photoRevision += 1 }
    }

    // MARK: - Kudos

    static func kudosID(to: String, day: String, from: String) -> CKRecord.ID {
        CKRecord.ID(recordName: "kudos-\(to)-\(day)-\(from)")
    }

    func gaveKudos(to profile: FriendProfile) -> Bool {
        guard let me = myProfileID else { return false }
        return kudosByFriend[profile.id]?.contains(me) == true
    }

    /// Gives kudos for a friend's finished day, or takes it back.
    func toggleKudos(for profile: FriendProfile) async {
        guard let me = myProfileID else { return }
        let id = Self.kudosID(to: profile.id, day: profile.dayKey, from: me)
        let giving = !gaveKudos(to: profile)
        // Update right away; undo if iCloud refuses.
        if giving { kudosByFriend[profile.id, default: []].insert(me) } else { kudosByFriend[profile.id]?.remove(me) }
        do {
            if giving {
                let record = CKRecord(recordType: "Kudos", recordID: id)
                record["from"] = me
                _ = try await db.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
                createdRecords.insert(id.recordName)
            } else {
                _ = try await db.modifyRecords(saving: [], deleting: [id])
                createdRecords.remove(id.recordName)
            }
            lastError = nil
        } catch {
            if giving { kudosByFriend[profile.id]?.remove(me) } else { kudosByFriend[profile.id, default: []].insert(me) }
            lastError = Self.describe(error)
        }
    }

    /// Who gave you kudos today, and who (you and your friends) gave each finished friend kudos.
    private func fetchKudos(_ fresh: [FriendProfile]) async {
        guard let me = myProfileID else { return }
        let myDay = lastPublished?.dayKey ?? FriendProfile.dayKey(for: .now)
        var lookups: [CKRecord.ID: (to: String, from: String)] = [:]
        for f in friendIDs {
            lookups[Self.kudosID(to: me, day: myDay, from: f)] = (me, f)
        }
        let finished = fresh.filter { $0.cleared && $0.isToday }
        // Checking every friend against every other friend grows fast; past 15 friends, only check your own kudos.
        let givers = friendIDs.count <= 15 ? [me] + friendIDs : [me]
        for p in finished {
            for g in givers where g != p.id {
                lookups[Self.kudosID(to: p.id, day: p.dayKey, from: g)] = (p.id, g)
            }
        }
        guard !lookups.isEmpty,
              let results = try? await db.records(for: Array(lookups.keys), desiredKeys: []) else { return }
        var received = Set<String>()
        var byFriend: [String: Set<String>] = [:]
        for (id, result) in results {
            guard case .success = result, let l = lookups[id] else { continue }
            if l.to == me { received.insert(l.from) } else { byFriend[l.to, default: []].insert(l.from) }
        }
        kudosReceived = received
        kudosByFriend = byFriend

        let names = Dictionary(fresh.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let new = received.filter { !seenKudos.contains("\(myDay)|\($0)") }
        newKudosNames += new.compactMap { names[$0] }.sorted()
        // Keep only today's keys so the list doesn't grow forever.
        seenKudos = Set(seenKudos.filter { $0.hasPrefix(myDay) }).union(new.map { "\(myDay)|\($0)" })
    }

    // MARK: - Invites

    /// Returns the current invite code, creating one if needed.
    func inviteCode() async -> String? {
        if let code = activeCode { return code }
        if demo { return "K7QX2M" }
        guard sharing, let me = myProfileID else { return nil }
        for _ in 0..<5 {
            let code = String((0..<6).map { _ in Self.alphabet.randomElement()! })
            let record = CKRecord(recordType: "Invite", recordID: CKRecord.ID(recordName: "invite-\(code)"))
            record["owner"] = me
            do {
                _ = try await db.save(record)
                createdRecords.insert(record.recordID.recordName)
                pendingCodes[code] = .now
                lastError = nil
                return code
            } catch let error as CKError where error.code == .serverRecordChanged {
                continue // That code exists already; try another.
            } catch {
                lastError = Self.describe(error)
                return nil
            }
        }
        return nil
    }

    static func normalize(_ code: String) -> String {
        code.uppercased().filter { alphabet.contains($0) }
    }

    /// Adds the code's owner as a friend and lets them know, so they add you back.
    func redeem(_ raw: String) async -> String? {
        let code = Self.normalize(raw)
        guard code.count == 6 else { return "Codes are 6 letters and numbers." }
        guard sharing, let me = myProfileID else {
            pendingRedeem = code
            return nil
        }
        do {
            let invite: CKRecord
            do {
                invite = try await db.record(for: CKRecord.ID(recordName: "invite-\(code)"))
            } catch let error as CKError where error.code == .unknownItem {
                return "No invite found for \(code). Check the code and try again."
            }
            guard let owner = invite["owner"] as? String else { return "That invite is broken. Ask for a new one." }
            guard owner != me else { return "That's your own code. Send it to a friend instead." }
            guard blocked[owner] == nil else { return "You blocked this person. Unblock them first under Blocked people." }
            if Date.now.timeIntervalSince(invite.creationDate ?? .now) > Self.codeLifetime {
                return "That code has expired. Ask your friend for a new one."
            }
            try await claimSlot(code: code, me: me)
            addFriend(owner)
            await refresh()
            return nil
        } catch {
            return Self.describe(error)
        }
    }

    private func claimSlot(code: String, me: String) async throws {
        let ids = Self.slots.map { CKRecord.ID(recordName: "accept-\(code)-\($0)") }
        let existing = try await db.records(for: ids)
        var free: [CKRecord.ID] = []
        for id in ids {
            switch existing[id] {
            case .success(let r)?:
                if r["profile"] as? String == me { return } // Already redeemed.
            default:
                free.append(id)
            }
        }
        for id in free {
            let record = CKRecord(recordType: "Accept", recordID: id)
            record["profile"] = me
            do {
                _ = try await db.save(record)
                createdRecords.insert(id.recordName)
                return
            } catch let error as CKError where error.code == .serverRecordChanged {
                continue // Someone took this slot a moment ago.
            }
        }
        throw FriendsError.codeFull
    }

    /// Picks up friends who redeemed one of your codes.
    private func collectAccepted() async {
        let now = Date.now
        pendingCodes = pendingCodes.filter { now.timeIntervalSince($0.value) < Self.codeLifetime }
        let ids = pendingCodes.keys.flatMap { code in Self.slots.map { CKRecord.ID(recordName: "accept-\(code)-\($0)") } }
        guard !ids.isEmpty, let results = try? await db.records(for: ids) else { return }
        for case .success(let record) in results.values {
            if let id = record["profile"] as? String, id != myProfileID { addFriend(id) }
        }
    }

    // MARK: - Friends

    func addFriend(_ id: String) {
        guard !friendIDs.contains(id), blocked[id] == nil else { return }
        friendIDs.append(id)
        saveLocal()
    }

    func remove(_ id: String) {
        friendIDs.removeAll { $0 == id }
        profiles.removeAll { $0.id == id }
        saveLocal()
    }

    func refresh() async {
        guard sharing, !isRefreshing, !demo else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        guard await checkAccount() else {
            if phase == .noAccount { lastError = "Sign in to iCloud in the Settings app to see friends' progress." }
            return
        }
        await collectAccepted()
        await fetchRequests()
        await ensureSubscriptions()
        await dropBlockers()
        guard !friendIDs.isEmpty else {
            profiles = []
            kudosReceived = []
            saveLocal()
            return
        }
        do {
            let results = try await db.records(for: friendIDs.map { CKRecord.ID(recordName: $0) }, desiredKeys: ["payload"])
            var fresh: [FriendProfile] = []
            var missing = Set<String>()
            for (id, result) in results {
                switch result {
                case .success(let record):
                    if let s = record["payload"] as? String,
                       let p = try? JSONDecoder().decode(FriendProfile.self, from: Data(s.utf8)) {
                        fresh.append(p)
                    }
                case .failure(let error):
                    if (error as? CKError)?.code == .unknownItem { missing.insert(id.recordName) }
                    else if let old = profiles.first(where: { $0.id == id.recordName }) { fresh.append(old) }
                }
            }
            profiles = fresh
            missingIDs = missing
            lastError = nil
            saveLocal()
            await syncPhotos(fresh)
            await fetchKudos(fresh)
        } catch {
            lastError = Self.describe(error)
        }
    }

    func saveLocal() {
        defaults.set(friendIDs, forKey: Keys.ids)
        if let data = try? JSONEncoder().encode(profiles) { defaults.set(data, forKey: Keys.cache) }
    }

    // MARK: - Block / report

    static func blockID(from: String, to: String) -> CKRecord.ID {
        CKRecord.ID(recordName: "block-\(from)-\(to)")
    }

    /// Removes them from your list, keeps them from being re-added, and tells their app to drop you.
    func block(_ profile: FriendProfile) async {
        await block(id: profile.id, name: profile.name)
    }

    func block(id: String, name: String) async {
        guard let me = myProfileID else { return }
        blocked[id] = name
        remove(id)
        incoming.removeAll { $0.id == id }
        if outgoing[id] != nil { await cancelRequest(to: id) }
        let record = CKRecord(recordType: "Block", recordID: Self.blockID(from: me, to: id))
        record["from"] = me
        do {
            _ = try await db.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
            createdRecords.insert(record.recordID.recordName)
            lastError = nil
        } catch {
            lastError = Self.describe(error)
        }
    }

    /// Lifts the block. They aren't re-added; you'd need to swap codes again.
    func unblock(_ id: String) async {
        blocked[id] = nil
        guard let me = myProfileID else { return }
        do {
            _ = try await db.modifyRecords(saving: [], deleting: [Self.blockID(from: me, to: id)])
            createdRecords.remove(Self.blockID(from: me, to: id).recordName)
        } catch {
            lastError = Self.describe(error)
        }
    }

    /// Drops friends who blocked you.
    private func dropBlockers() async {
        guard let me = myProfileID, !friendIDs.isEmpty else { return }
        let ids = friendIDs.map { Self.blockID(from: $0, to: me) }
        guard let results = try? await db.records(for: ids, desiredKeys: []) else { return }
        for (id, result) in results {
            guard case .success = result else { continue }
            let blocker = String(id.recordName.dropFirst("block-".count).dropLast(me.count + 1))
            remove(blocker)
        }
    }

    enum ReportReason: String, CaseIterable, Identifiable {
        case photo = "Inappropriate photo"
        case name = "Offensive name or title"
        case harassment = "Harassment or bullying"
        case other = "Something else"
        var id: String { rawValue }
    }

    /// Sends a report for the developer to review. Returns an error message, or nil on success.
    func report(_ profile: FriendProfile, reason: ReportReason) async -> String? {
        guard let me = myProfileID else { return "Sign in to iCloud to send a report." }
        let record = CKRecord(recordType: "Report", recordID: CKRecord.ID(recordName: "report-\(UUID().uuidString)"))
        record["reporter"] = me
        record["reported"] = profile.id
        record["reason"] = reason.rawValue
        record["name"] = profile.name
        do {
            _ = try await db.save(record)
            return nil
        } catch {
            return Self.describe(error)
        }
    }

    // MARK: - Errors

    enum FriendsError: LocalizedError {
        case codeFull
        var errorDescription: String? { "That code has been used by 10 friends already. Ask for a new one." }
    }

    static func describe(_ error: Error) -> String {
        guard let ck = error as? CKError else { return error.localizedDescription }
        switch ck.code {
        case .notAuthenticated: return "Sign in to iCloud in the Settings app to use Friends."
        case .networkUnavailable, .networkFailure: return "You're offline. Friends will update when you're back online."
        case .quotaExceeded, .requestRateLimited, .serviceUnavailable, .zoneBusy:
            return "iCloud is busy. Try again in a minute."
        default: return "Couldn't reach iCloud. Try again later. (Error \(ck.code.rawValue))"
        }
    }

    // MARK: - Schema (debug builds)

    #if DEBUG
    /// CloudKit creates record types the first time a development build saves them. This saves one of each, then deletes them.
    func bootstrapSchema() async {
        guard await checkAccount() else {
            print("[StayFit] schema bootstrap skipped: no iCloud account")
            return
        }
        let profile = CKRecord(recordType: "Profile", recordID: CKRecord.ID(recordName: "schema-profile"))
        profile["payload"] = "{}"
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("schema.jpg")
        try? Data([0xFF, 0xD8, 0xFF, 0xD9]).write(to: tmp)
        profile["photo"] = CKAsset(fileURL: tmp)
        let kudos = CKRecord(recordType: "Kudos", recordID: CKRecord.ID(recordName: "schema-kudos"))
        kudos["from"] = "schema"
        let block = CKRecord(recordType: "Block", recordID: CKRecord.ID(recordName: "schema-block"))
        block["from"] = "schema"
        let report = CKRecord(recordType: "Report", recordID: CKRecord.ID(recordName: "schema-report"))
        report["reporter"] = "schema"
        report["reported"] = "schema"
        report["reason"] = "schema"
        report["name"] = "schema"
        let invite = CKRecord(recordType: "Invite", recordID: CKRecord.ID(recordName: "schema-invite"))
        invite["owner"] = "schema"
        let accept = CKRecord(recordType: "Accept", recordID: CKRecord.ID(recordName: "schema-accept"))
        accept["profile"] = "schema"
        let handle = CKRecord(recordType: "Handle", recordID: CKRecord.ID(recordName: "schema-handle"))
        handle["owner"] = "schema"
        handle["username"] = "schema"
        handle["name"] = "schema"
        handle["nameKey"] = "schema"
        let request = CKRecord(recordType: "Request", recordID: CKRecord.ID(recordName: "schema-request"))
        request["from"] = "schema"
        request["to"] = "schema"
        request["fromName"] = "schema"
        request["fromUsername"] = "schema"
        let reply = CKRecord(recordType: "Reply", recordID: CKRecord.ID(recordName: "schema-reply"))
        reply["from"] = "schema"
        reply["to"] = "schema"
        reply["fromName"] = "schema"
        let board = CKRecord(recordType: "Board", recordID: CKRecord.ID(recordName: "schema-board"))
        board["owner"] = "schema"
        board["name"] = "schema"
        board["username"] = "schema"
        board["level"] = 1 as Int64
        board["streak"] = 0 as Int64
        board["totalXP"] = 0 as Int64
        board["weekXP"] = 0 as Int64
        board["weekKey"] = "schema"
        let ban = CKRecord(recordType: "Ban", recordID: CKRecord.ID(recordName: "schema-ban"))
        ban["reason"] = "schema"
        do {
            let all = [profile, invite, accept, kudos, block, report, handle, request, reply, board, ban]
            let (saved, _) = try await db.modifyRecords(saving: all, deleting: [], savePolicy: .allKeys)
            var ok = true
            for (id, r) in saved { if case .failure(let e) = r { ok = false; print("[StayFit] schema save failed \(id.recordName): \(e)") } }
            _ = try await db.modifyRecords(saving: [], deleting: all.map(\.recordID))
            if ok { print("[StayFit] schema bootstrap OK: Profile(payload, photo), Invite, Accept, Kudos, Block, Report, Handle, Request, Reply, Board, Ban") }
        } catch {
            print("[StayFit] schema bootstrap failed: \(error)")
        }
    }
    #endif
}

/// Profile photos on disk: yours, plus a cache of friends'.
enum ProfilePhotos {
    private static let cache = NSCache<NSURL, UIImage>()

    static var folder: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ProfilePhotos", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var myURL: URL { folder.appendingPathComponent("me.jpg") }

    static func friendURL(_ id: String) -> URL { folder.appendingPathComponent("\(id).jpg") }

    static func load(_ url: URL) -> UIImage? {
        if let hit = cache.object(forKey: url as NSURL) { return hit }
        guard let image = UIImage(contentsOfFile: url.path) else { return nil }
        cache.setObject(image, forKey: url as NSURL)
        return image
    }

    static func write(_ data: Data, to url: URL) -> Bool {
        forget(url)
        return (try? data.write(to: url, options: .atomic)) != nil
    }

    static func forget(_ url: URL) { cache.removeObject(forKey: url as NSURL) }

    /// Center square, 320 x 320, JPEG. About 20–40 KB.
    static func squareJPEG(_ image: UIImage, side: CGFloat = 320) -> Data? {
        let size = image.size
        let edge = min(size.width, size.height)
        guard edge > 0 else { return nil }
        let scale = side / edge
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let out = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            let w = size.width * scale, h = size.height * scale
            image.draw(in: CGRect(x: (side - w) / 2, y: (side - h) / 2, width: w, height: h))
        }
        return out.jpegData(compressionQuality: 0.75)
    }
}
