import CloudKit
import Foundation

/// One row on the leaderboard.
struct LeaderboardEntry: Codable, Identifiable, Equatable {
    /// Profile ID.
    var id: String
    var name: String
    var username: String?
    var level: Int
    var streak: Int
    var totalXP: Int
    var weekXP: Int
    var weekKey: String
}

enum BoardKind: String, CaseIterable, Identifiable {
    case week = "This week"
    case allTime = "All time"
    var id: String { rawValue }
}

extension FriendProfile {
    /// Just enough of a profile to report or block someone you only know from the leaderboard.
    static func stub(id: String, name: String, username: String?) -> FriendProfile {
        FriendProfile(id: id, name: name, streak: 0, longestStreak: 0, level: 1, totalXP: 0, daysCleared: 0,
                      dayKey: "", isTrainingDay: false, completion: 0, cleared: false, clearedAt: nil, exercises: [],
                      achievements: [], achievementTotal: 0, updatedAt: .now, username: username)
    }
}

/// The global leaderboard: people who opt in publish a small score record; everyone can read the top 100.
extension Friends {
    static let boardLimit = 100

    static func boardName(_ profileID: String) -> String { "board-\(profileID)" }
    static func banName(_ profileID: String) -> String { "ban-\(profileID)" }

    /// Your score as it would appear on the board right now.
    func myBoardEntry(store: TrainingStore) -> LeaderboardEntry? {
        guard let me = myProfileID ?? (demo ? "demo-me" : nil) else { return nil }
        return LeaderboardEntry(id: me, name: myName, username: myUsername, level: store.progress.level,
                          streak: store.progress.streak, totalXP: store.progress.totalXP, weekXP: store.weekXP,
                          weekKey: LeaderboardMath.weekKey(for: store.today))
    }

    /// Turns the leaderboard on: publishes your score. Returns an error message, or nil on success.
    func joinLeaderboard(store: TrainingStore) async -> String? {
        guard myUsername != nil else { return "Pick a username first." }
        onLeaderboard = true
        lastBoard = nil
        lastError = nil
        await publishBoard(store: store)
        if let e = lastError { onLeaderboard = false; return e }
        return nil
    }

    /// Takes your score off the board.
    func leaveLeaderboard() async {
        onLeaderboard = false
        lastBoard = nil
        guard !demo, let me = myProfileID else { return }
        do {
            _ = try await db.modifyRecords(saving: [], deleting: [CKRecord.ID(recordName: Self.boardName(me))])
        } catch {
            lastError = Self.describe(error)
        }
    }

    /// Uploads your score if you're on the board and it changed.
    func publishBoard(store: TrainingStore) async {
        guard onLeaderboard, sharing, !demo, myUsername != nil, let entry = myBoardEntry(store: store),
              entry != lastBoard else { return }
        let record = CKRecord(recordType: "Board", recordID: CKRecord.ID(recordName: Self.boardName(entry.id)))
        record["owner"] = entry.id
        record["name"] = entry.name
        record["username"] = entry.username
        record["level"] = Int64(entry.level)
        record["streak"] = Int64(entry.streak)
        record["totalXP"] = Int64(entry.totalXP)
        record["weekXP"] = Int64(entry.weekXP)
        record["weekKey"] = entry.weekKey
        do {
            _ = try await db.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
            lastBoard = entry
            lastError = nil
        } catch {
            lastError = Self.describe(error)
        }
    }

    /// The top 100 for this week or all time, leaving out people you blocked, people who blocked you,
    /// and people the developer banned.
    func fetchBoard(_ kind: BoardKind, store: TrainingStore) async -> (entries: [LeaderboardEntry], error: String?) {
        #if DEBUG
        if demo { return (DemoData.boardEntries(kind, me: myBoardEntry(store: store)), nil) }
        #endif
        let weekKey = LeaderboardMath.weekKey(for: store.today)
        let query: CKQuery
        switch kind {
        case .week:
            query = CKQuery(recordType: "Board", predicate: NSPredicate(format: "weekKey == %@", weekKey))
            query.sortDescriptors = [NSSortDescriptor(key: "weekXP", ascending: false)]
        case .allTime:
            query = CKQuery(recordType: "Board", predicate: NSPredicate(format: "totalXP > 0"))
            query.sortDescriptors = [NSSortDescriptor(key: "totalXP", ascending: false)]
        }
        do {
            let (matches, _) = try await db.records(matching: query, resultsLimit: Self.boardLimit)
            var entries: [LeaderboardEntry] = []
            for case .success(let r) in matches.map(\.1) {
                guard let owner = r["owner"] as? String, let name = r["name"] as? String else { continue }
                let total = Int(r["totalXP"] as? Int64 ?? 0)
                let week = Int(r["weekXP"] as? Int64 ?? 0)
                // Scores that can't be real are left out.
                guard total >= 0, week >= 0, week <= total else { continue }
                entries.append(LeaderboardEntry(id: owner, name: name, username: r["username"] as? String,
                                          level: Int(r["level"] as? Int64 ?? 1), streak: Int(r["streak"] as? Int64 ?? 0),
                                          totalXP: total, weekXP: week, weekKey: r["weekKey"] as? String ?? ""))
            }
            entries = entries.filter { blocked[$0.id] == nil }
            let cards = await removingBlockers(entries.map { PersonCard(id: $0.id, name: $0.name, username: $0.username) })
            let allowed = Set(cards.map(\.id))
            let banned = await bannedIDs(entries.map(\.id))
            entries = entries.filter { allowed.contains($0.id) && !banned.contains($0.id) }
            return (entries, nil)
        } catch {
            if let ck = error as? CKError, ck.code == .invalidArguments {
                return ([], "The leaderboard isn't set up yet. Try again later.")
            }
            return ([], Self.describe(error))
        }
    }

    /// Profile IDs the developer has banned (a `Ban` record exists for them).
    func bannedIDs(_ ids: [String]) async -> Set<String> {
        guard !demo, !ids.isEmpty else { return [] }
        let recordIDs = ids.map { CKRecord.ID(recordName: Self.banName($0)) }
        guard let results = try? await db.records(for: recordIDs, desiredKeys: []) else { return [] }
        return Set(results.compactMap { id, result in
            guard case .success = result else { return nil }
            return String(id.recordName.dropFirst("ban-".count))
        })
    }
}
