import Foundation

/// Username rules, the name-search key, and a basic filter for offensive names.
/// Pure functions, so they're unit tested.
enum NameRules {
    static let usernameLength = 3...20
    static let nameMaxLength = 24
    private static let usernameCharacters = Set("abcdefghijklmnopqrstuvwxyz0123456789_.")

    enum UsernameProblem: Equatable {
        case tooShort, tooLong, badCharacters, mustStartWithLetter, dots, reserved, offensive

        var message: String {
            switch self {
            case .tooShort: return "Usernames need at least \(NameRules.usernameLength.lowerBound) characters."
            case .tooLong: return "Usernames can be up to \(NameRules.usernameLength.upperBound) characters."
            case .badCharacters: return "Use only letters, numbers, _ and ."
            case .mustStartWithLetter: return "Start with a letter."
            case .dots: return "Dots can't be at the end or next to each other."
            case .reserved: return "That username isn't available."
            case .offensive: return "Pick a different username."
            }
        }
    }

    /// Lowercases and strips spaces and a leading @.
    static func normalizeUsername(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while s.hasPrefix("@") { s.removeFirst() }
        return s
    }

    /// Nil if the (already normalized) username is allowed.
    static func usernameProblem(_ u: String) -> UsernameProblem? {
        if u.count < usernameLength.lowerBound { return .tooShort }
        if u.count > usernameLength.upperBound { return .tooLong }
        if !u.allSatisfy(usernameCharacters.contains) { return .badCharacters }
        if let first = u.first, !first.isLetter { return .mustStartWithLetter }
        if u.hasSuffix(".") || u.contains("..") { return .dots }
        if reserved.contains(u.replacingOccurrences(of: "_", with: "").replacingOccurrences(of: ".", with: "")) {
            return .reserved
        }
        if isOffensive(u) { return .offensive }
        return nil
    }

    /// Nil if the display name is allowed, otherwise why not.
    static func nameProblem(_ raw: String) -> String? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return "Enter a name." }
        if name.count > nameMaxLength { return "Names can be up to \(nameMaxLength) characters." }
        if isOffensive(name) { return "Pick a different name." }
        return nil
    }

    /// What name search matches against: lowercased, accents removed, spaces collapsed.
    static func searchKey(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    /// Looks like a username someone typed (so search tries an exact username match).
    static func looksLikeUsername(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespaces)
        return t.hasPrefix("@") || (!t.contains(" ") && usernameProblem(normalizeUsername(t)) == nil)
    }

    // MARK: - Filter

    static let reserved: Set<String> = [
        "admin", "administrator", "stayfit", "gymless", "support", "help", "apple", "moderator", "mod", "official",
        "staff", "team", "root", "system", "null", "undefined", "everyone", "security", "colinfriedel",
    ]

    /// Caught anywhere in the text, even inside other words.
    private static let anywhere = [
        "fuck", "nigger", "nigga", "faggot", "porn", "motherf", "jizz", "dildo", "kkk",
    ]

    /// Caught at the start or end of a word, because they also turn up inside names (Matsushita, Scunthorpe).
    private static let wordEdges = [
        "shit", "cunt", "whore", "slut", "retard", "bitch", "molest", "hitler", "penis", "vagina", "asshole",
        "dickhead", "wanker", "bastard",
    ]

    /// Caught only as a whole word, because they're inside ordinary words (pass, peacock, essex…).
    private static let wholeWords: Set<String> = [
        "ass", "cock", "dick", "sex", "rape", "fag", "fags", "tits", "anal", "nazi", "kike", "chink", "spic",
        "cum", "twat", "wank", "coon", "homo", "hoe", "hoes", "nig", "boob", "boobs", "piss", "prick",
    ]

    private static let leet: [Character: Character] = [
        "0": "o", "1": "i", "3": "e", "4": "a", "5": "s", "7": "t", "@": "a", "$": "s", "!": "i",
    ]

    static func isOffensive(_ text: String) -> Bool {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .lowercased()
        let mapped = String(folded.map { leet[$0] ?? $0 })
        let lettersOnly = String(mapped.filter { $0.isLetter })
        if anywhere.contains(where: lettersOnly.contains) { return true }
        let words = mapped.split { !$0.isLetter }.map(String.init)
        if words.contains(where: wholeWords.contains) { return true }
        return (words + [lettersOnly]).contains { word in
            wordEdges.contains { word.hasPrefix($0) || word.hasSuffix($0) }
        }
    }
}
