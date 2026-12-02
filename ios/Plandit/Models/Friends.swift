import Foundation

/// Someone on Plandit, as friends see them: their username (if they chose one) and first name.
nonisolated struct FriendPerson: Codable, Equatable, Hashable, Sendable {
    var username: String?
    var firstName: String

    /// "Sofia (@sofia.m)", "@sofia.m", "Sofia", or "A friend".
    var displayName: String {
        switch (firstName.isEmpty, username) {
        case (false, let handle?): "\(firstName) (@\(handle))"
        case (true, let handle?): "@\(handle)"
        case (false, nil): firstName
        case (true, nil): "A friend"
        }
    }
}

/// A pending request, mine or theirs.
nonisolated struct FriendRequestRow: Codable, Equatable, Hashable, Sendable, Identifiable {
    var id: Int
    var username: String?
    var firstName: String

    var person: FriendPerson { FriendPerson(username: username, firstName: firstName) }
}

/// `GET /api/friends/`.
nonisolated struct FriendsOverview: Codable, Equatable, Sendable {
    var username: String?
    var friends: [FriendPerson]
    var incoming: [FriendRequestRow]
    var outgoing: [FriendRequestRow]

    static let empty = FriendsOverview(username: nil, friends: [], incoming: [], outgoing: [])
}

/// How a search result relates to me.
nonisolated enum FriendStatus: String, Codable, Sendable {
    case none, requested, incoming, friends
}

nonisolated struct FriendSearchResult: Codable, Equatable, Hashable, Sendable, Identifiable {
    var username: String
    var firstName: String
    var status: FriendStatus

    var id: String { username }
}

/// What a friends call can say went wrong, in the server's words when it gave some.
nonisolated enum FriendsError: Error, Equatable, LocalizedError {
    case rejected(String)
    case offline

    var errorDescription: String? {
        switch self {
        case .rejected(let message): message
        case .offline: "Couldn't reach Plandit. Check your connection and try again."
        }
    }
}

/// Friend invite links: `https://plandit.app/f/<token>` (or the API's host until the site forwards `/f/`).
nonisolated enum FriendInviteLink {
    static let hosts: Set<String> = ["plandit.app", "www.plandit.app", "plandit-api.onrender.com"]

    /// The token in the first friend invite link in `text`, if any.
    static func token(in text: String) -> String? {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        for word in words {
            guard let url = URL(string: word), let host = url.host?.lowercased(), hosts.contains(host) else { continue }
            let parts = url.path.split(separator: "/").map(String.init)
            if parts.count == 2, parts[0] == "f", (16...64).contains(parts[1].count),
               parts[1].allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) {
                return parts[1]
            }
        }
        return nil
    }
}

/// Local username checks, the same rules as the server, so the app can say what's wrong before asking.
nonisolated enum UsernameRules {
    static let range = 3...20

    static func clean(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasPrefix("@") { text.removeFirst() }
        return text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Why it can't be used, or nil. The server has the last word (taken, reserved).
    static func problem(_ handle: String) -> String? {
        guard range.contains(handle.count) else { return "Use 3 to 20 characters." }
        let allowed = handle.allSatisfy { ($0.isASCII && ($0.isLetter || $0.isNumber)) || $0 == "." || $0 == "_" }
        guard allowed, let first = handle.first, let last = handle.last,
              first.isLetter || first.isNumber, last.isLetter || last.isNumber else {
            return "Use letters, numbers, dots and underscores, starting and ending with a letter or number."
        }
        if handle.contains("..") || handle.contains("__") { return "Don't use two dots or two underscores in a row." }
        return nil
    }
}
