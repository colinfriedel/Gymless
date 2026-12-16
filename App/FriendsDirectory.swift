import CloudKit
import Foundation

/// Someone in search results or a friend request.
struct PersonCard: Codable, Identifiable, Hashable {
    /// Their profile ID.
    var id: String
    var name: String
    var username: String?
}

/// Usernames, search and friend requests.
extension Friends {
    static let subscriptionIDs = ["friend-requests", "friend-replies"]

    static func handleName(_ username: String) -> String { "handle-\(username)" }
    static func requestName(from: String, to: String) -> String { "request-\(from)-\(to)" }
    static func replyName(from: String, to: String) -> String { "reply-\(from)-\(to)" }

    // MARK: - Usernames

    enum UsernameStatus: Equatable {
        case invalid(String), available, taken, yours, unknown(String)
    }

    /// Whether a username can be claimed. Looks it up in iCloud, so call it after the person stops typing.
    func usernameStatus(_ raw: String) async -> UsernameStatus {
        let u = NameRules.normalizeUsername(raw)
        if let problem = NameRules.usernameProblem(u) { return .invalid(problem.message) }
        if u == myUsername { return .yours }
        if demo { return .available }
        do {
            let record = try await db.record(for: CKRecord.ID(recordName: Self.handleName(u)))
            return record["owner"] as? String == myProfileID ? .yours : .taken
        } catch let error as CKError where error.code == .unknownItem {
            return .available
        } catch {
            return .unknown(Self.describe(error))
        }
    }

    /// Claims a username (dropping your old one). Returns an error message, or nil on success.
    func claimUsername(_ raw: String) async -> String? {
        let u = NameRules.normalizeUsername(raw)
        if let problem = NameRules.usernameProblem(u) { return problem.message }
        if demo { myUsername = u; return nil }
        if myProfileID == nil { await checkAccount() }
        guard let me = myProfileID else { return "Sign in to iCloud in the Settings app to use Friends." }
        let id = CKRecord.ID(recordName: Self.handleName(u))
        do {
            do {
                let existing = try await db.record(for: id)
                guard existing["owner"] as? String == me else { return "@\(u) is taken. Try another." }
            } catch let error as CKError where error.code == .unknownItem {
                let record = makeHandle(id: id, username: u, me: me)
                do {
                    _ = try await db.save(record)
                } catch let error as CKError where error.code == .serverRecordChanged {
                    return "@\(u) was just taken. Try another."
                }
            }
            if let old = myUsername, old != u {
                _ = try? await db.modifyRecords(saving: [], deleting: [CKRecord.ID(recordName: Self.handleName(old))])
            }
            myUsername = u
            await updateHandle()
            return nil
        } catch {
            return Self.describe(error)
        }
    }

    private func makeHandle(id: CKRecord.ID, username: String, me: String) -> CKRecord {
        let record = CKRecord(recordType: "Handle", recordID: id)
        record["owner"] = me
        record["username"] = username
        record["name"] = myName
        record["nameKey"] = discoverable ? NameRules.searchKey(myName) : nil
        return record
    }

    /// Saves your current name and search setting to your username record.
    func updateHandle() async {
        guard !demo, let me = myProfileID, let u = myUsername else { return }
        let record = makeHandle(id: CKRecord.ID(recordName: Self.handleName(u)), username: u, me: me)
        do {
            _ = try await db.modifyRecords(saving: [record], deleting: [], savePolicy: .changedKeys)
        } catch {
            lastError = Self.describe(error)
        }
    }

    // MARK: - Search

    /// Finds people by exact username, and by name among people who allow it.
    /// Leaves out you, people you blocked and people who blocked you.
    func search(_ text: String) async -> (results: [PersonCard], error: String?) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return ([], nil) }
        #if DEBUG
        if demo { return (DemoData.searchResults(trimmed), nil) }
        #endif
        var found: [PersonCard] = []
        var problem: String?

        if NameRules.looksLikeUsername(trimmed) {
            let u = NameRules.normalizeUsername(trimmed)
            if let record = try? await db.record(for: CKRecord.ID(recordName: Self.handleName(u))),
               let card = Self.card(from: record) {
                found.append(card)
            }
        }
        let key = NameRules.searchKey(trimmed.hasPrefix("@") ? String(trimmed.dropFirst()) : trimmed)
        if key.count >= 2 {
            let query = CKQuery(recordType: "Handle", predicate: NSPredicate(format: "nameKey BEGINSWITH %@", key))
            do {
                let (matches, _) = try await db.records(matching: query, desiredKeys: ["owner", "username", "name"],
                                                        resultsLimit: 25)
                for case .success(let record) in matches.map(\.1) {
                    if let card = Self.card(from: record) { found.append(card) }
                }
            } catch {
                if found.isEmpty { problem = Self.searchError(error) }
            }
        }

        var seen = Set<String>()
        found = found.filter { seen.insert($0.id).inserted && $0.id != myProfileID && blocked[$0.id] == nil }
        found = await removingBlockers(found)
        let banned = await bannedIDs(found.map(\.id))
        found = found.filter { !banned.contains($0.id) }
        return (found, found.isEmpty ? problem : nil)
    }

    private static func card(from record: CKRecord) -> PersonCard? {
        guard let owner = record["owner"] as? String, let name = record["name"] as? String else { return nil }
        return PersonCard(id: owner, name: name, username: record["username"] as? String)
    }

    private static func searchError(_ error: Error) -> String {
        if let ck = error as? CKError, ck.code == .invalidArguments {
            // A missing index in the CloudKit Console shows up as invalid arguments.
            return "Name search isn't set up yet. Search by @username instead."
        }
        return describe(error)
    }

    /// Drops people who blocked you.
    func removingBlockers(_ cards: [PersonCard]) async -> [PersonCard] {
        guard let me = myProfileID, !cards.isEmpty else { return cards }
        let ids = cards.map { Self.blockID(from: $0.id, to: me) }
        guard let results = try? await db.records(for: ids, desiredKeys: []) else { return cards }
        let blockers = Set(results.compactMap { id, result -> String? in
            guard case .success = result else { return nil }
            return cards.first { Self.blockID(from: $0.id, to: me) == id }?.id
        })
        return cards.filter { !blockers.contains($0.id) }
    }

    // MARK: - Requests

    enum Relation { case me, friend, requested, incoming, none }

    func relation(to id: String) -> Relation {
        if id == myProfileID { return .me }
        if friendIDs.contains(id) { return .friend }
        if outgoing[id] != nil { return .requested }
        if incoming.contains(where: { $0.id == id }) { return .incoming }
        return .none
    }

    /// Sends a friend request. If they already asked you, accepts theirs instead.
    func sendRequest(to card: PersonCard) async -> String? {
        if let theirs = incoming.first(where: { $0.id == card.id }) { return await accept(theirs) }
        guard relation(to: card.id) == .none else { return nil }
        if demo { outgoing[card.id] = card; return nil }
        guard let me = myProfileID else { return "Sign in to iCloud in the Settings app to use Friends." }
        let id = CKRecord.ID(recordName: Self.requestName(from: me, to: card.id))
        let record = CKRecord(recordType: "Request", recordID: id)
        record["from"] = me
        record["to"] = card.id
        record["fromName"] = myName
        record["fromUsername"] = myUsername
        outgoing[card.id] = card
        do {
            _ = try await db.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
            createdRecords.insert(id.recordName)
            return nil
        } catch {
            outgoing[card.id] = nil
            return Self.describe(error)
        }
    }

    func cancelRequest(to id: String) async {
        outgoing[id] = nil
        guard !demo, let me = myProfileID else { return }
        let name = Self.requestName(from: me, to: id)
        _ = try? await db.modifyRecords(saving: [], deleting: [CKRecord.ID(recordName: name)])
        createdRecords.remove(name)
    }

    /// Adds them and tells their app, which adds you back.
    func accept(_ card: PersonCard) async -> String? {
        incoming.removeAll { $0.id == card.id }
        declined.remove(card.id)
        if demo { addFriend(card.id); return nil }
        guard let me = myProfileID else { return "Sign in to iCloud in the Settings app to use Friends." }
        let id = CKRecord.ID(recordName: Self.replyName(from: me, to: card.id))
        let record = CKRecord(recordType: "Reply", recordID: id)
        record["from"] = me
        record["to"] = card.id
        record["fromName"] = myName
        do {
            _ = try await db.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
            createdRecords.insert(id.recordName)
        } catch {
            incoming.append(card)
            return Self.describe(error)
        }
        addFriend(card.id)
        // If you'd also asked them, your request is answered too.
        if outgoing[card.id] != nil { await cancelRequest(to: card.id) }
        await refresh()
        return nil
    }

    /// Hides their request. They aren't told.
    func decline(_ card: PersonCard) {
        incoming.removeAll { $0.id == card.id }
        declined.insert(card.id)
    }

    /// Picks up new requests to you, and answers to requests you sent.
    func fetchRequests() async {
        guard !demo, let me = myProfileID else { return }

        // Incoming.
        let query = CKQuery(recordType: "Request", predicate: NSPredicate(format: "to == %@", me))
        if let (matches, _) = try? await db.records(matching: query,
                                                   desiredKeys: ["from", "fromName", "fromUsername"],
                                                   resultsLimit: 100) {
            var cards: [PersonCard] = []
            for case .success(let record) in matches.map(\.1) {
                guard let from = record["from"] as? String, let name = record["fromName"] as? String,
                      from != me, blocked[from] == nil, !declined.contains(from), !friendIDs.contains(from)
                else { continue }
                cards.append(PersonCard(id: from, name: name, username: record["fromUsername"] as? String))
            }
            let known = Set(incoming.map(\.id))
            newRequestNames += cards.filter { !known.contains($0.id) && outgoing[$0.id] == nil }.map(\.name)
            incoming = cards.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            // Both asked each other: that's a yes from both.
            for card in cards where outgoing[card.id] != nil { _ = await accept(card) }
        }

        // Answers to requests you sent.
        guard !outgoing.isEmpty else { return }
        let ids = outgoing.keys.map { CKRecord.ID(recordName: Self.replyName(from: $0, to: me)) }
        guard let results = try? await db.records(for: ids, desiredKeys: []) else { return }
        for (id, result) in results {
            guard case .success = result else { continue }
            let them = String(id.recordName.dropFirst("reply-".count).dropLast(me.count + 1))
            if let card = outgoing[them] { newAcceptedNames.append(card.name) }
            addFriend(them)
            await cancelRequest(to: them)
        }
    }

    // MARK: - Notifications

    /// Push notifications for new requests to you and for accepted requests. Saved once per launch.
    func ensureSubscriptions() async {
        guard !demo, !subscribed, sharing, let me = myProfileID else { return }
        func make(_ id: String, type: String, text: String) -> CKQuerySubscription {
            let sub = CKQuerySubscription(recordType: type, predicate: NSPredicate(format: "to == %@", me),
                                          subscriptionID: id, options: [.firesOnRecordCreation])
            let info = CKSubscription.NotificationInfo()
            // With no Localizable.strings entry, the key itself is the format.
            info.alertLocalizationKey = text
            info.alertLocalizationArgs = ["fromName"]
            info.soundName = "default"
            sub.notificationInfo = info
            return sub
        }
        let subs = [
            make(Self.subscriptionIDs[0], type: "Request", text: "%1$@ sent you a friend request"),
            make(Self.subscriptionIDs[1], type: "Reply", text: "%1$@ accepted your friend request"),
        ]
        if (try? await db.modifySubscriptions(saving: subs, deleting: [])) != nil { subscribed = true }
    }
}
