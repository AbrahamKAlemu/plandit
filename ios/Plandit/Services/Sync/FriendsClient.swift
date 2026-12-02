import Foundation

/// The friends API (`/api/friends/...`), behind a protocol so tests and `-skipAuth` UI tests
/// don't need the server.
nonisolated protocol FriendsServing: Sendable {
    func overview() async throws -> FriendsOverview
    func setUsername(_ username: String) async throws -> String
    func search(_ query: String) async throws -> [FriendSearchResult]
    /// Ask to be friends. Returns the new status: requested, or friends if they had asked me.
    func request(_ username: String) async throws -> FriendStatus
    func accept(_ requestID: Int) async throws
    /// Decline theirs or cancel mine.
    func removeRequest(_ requestID: Int) async throws
    func unfriend(_ username: String) async throws
    func inviteURL() async throws -> URL
    func newInviteURL() async throws -> URL
    /// Opening someone's invite link: friends now. Returns who.
    func acceptInvite(_ token: String) async throws -> FriendPerson
}

nonisolated struct FriendsClient: FriendsServing {
    let api: PlanditAPIClient

    private static let root = "api/friends/"

    func overview() async throws -> FriendsOverview {
        try await decode(FriendsOverview.self, from: call("GET", Self.root))
    }

    func setUsername(_ username: String) async throws -> String {
        struct Body: Encodable { var username: String }
        struct Answer: Decodable { var username: String }
        return try await decode(Answer.self, from: call("PUT", Self.root + "username/", data: JSONEncoder().encode(Body(username: username)))).username
    }

    func search(_ query: String) async throws -> [FriendSearchResult] {
        struct Answer: Decodable { var results: [FriendSearchResult] }
        let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&+=?#"))) ?? ""
        return try await decode(Answer.self, from: call("GET", Self.root + "search/?q=\(q)")).results
    }

    func request(_ username: String) async throws -> FriendStatus {
        struct Body: Encodable { var username: String }
        struct Answer: Decodable { var status: FriendStatus }
        return try await decode(Answer.self, from: call("POST", Self.root + "requests/", data: JSONEncoder().encode(Body(username: username)))).status
    }

    func accept(_ requestID: Int) async throws {
        _ = try await call("POST", Self.root + "requests/\(requestID)/accept/")
    }

    func removeRequest(_ requestID: Int) async throws {
        _ = try await call("DELETE", Self.root + "requests/\(requestID)/", allowing: [404])
    }

    func unfriend(_ username: String) async throws {
        let handle = username.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? username
        _ = try await call("DELETE", Self.root + "\(handle)/", allowing: [404])
    }

    func inviteURL() async throws -> URL {
        struct Answer: Decodable { var url: URL }
        return try await decode(Answer.self, from: call("GET", Self.root + "invite/")).url
    }

    func newInviteURL() async throws -> URL {
        struct Answer: Decodable { var url: URL }
        return try await decode(Answer.self, from: call("POST", Self.root + "invite/")).url
    }

    func acceptInvite(_ token: String) async throws -> FriendPerson {
        struct Answer: Decodable { var username: String?; var firstName: String }
        let answer = try await decode(Answer.self, from: call("POST", Self.root + "invite/\(token)/accept/"))
        return FriendPerson(username: answer.username, firstName: answer.firstName)
    }

    // MARK: - Plumbing

    /// The response body for 2xx (and any status in `allowing`); a server message as
    /// `FriendsError.rejected` for 400, 404 and 409; `.offline` when there was no answer.
    private func call(_ method: String, _ path: String, data: Data? = nil, allowing: Set<Int> = []) async throws -> Data {
        let answer: (Data, HTTPURLResponse)
        do {
            answer = try await api.send(method, path: path, body: data)
        } catch APIError.network {
            throw FriendsError.offline
        }
        let (bytes, http) = answer
        if 200..<300 ~= http.statusCode || allowing.contains(http.statusCode) { return bytes }
        if [400, 404, 409].contains(http.statusCode) {
            let detail = (try? JSONDecoder().decode([String: String].self, from: bytes))?["detail"]
            throw FriendsError.rejected(detail ?? "That didn't work. Try again.")
        }
        throw APIError.status(http.statusCode)
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do { return try JSONDecoder().decode(type, from: data) } catch { throw APIError.invalidResponse }
    }
}

#if DEBUG
/// `-fakeFriends`: a small world of friends without the server, for UI tests. Sofia already asked
/// you, Andre is a friend, and Amara and Grace can be found by username.
actor FakeFriendsService: FriendsServing {
    private var username: String?
    private var friends: [FriendPerson] = [FriendPerson(username: "andre.t", firstName: "Andre")]
    private var incoming: [FriendRequestRow] = [FriendRequestRow(id: 1, username: "sofia.m", firstName: "Sofia")]
    private var outgoing: [FriendRequestRow] = []
    private let people: [FriendPerson] = [
        FriendPerson(username: "amara_o", firstName: "Amara"),
        FriendPerson(username: "andre.t", firstName: "Andre"),
        FriendPerson(username: "grace.lee", firstName: "Grace"),
        FriendPerson(username: "sofia.m", firstName: "Sofia"),
    ]
    private var nextID = 10

    init(username: String? = nil) { self.username = username }

    func overview() async throws -> FriendsOverview {
        FriendsOverview(username: username, friends: friends, incoming: incoming, outgoing: outgoing)
    }

    func setUsername(_ raw: String) async throws -> String {
        let handle = UsernameRules.clean(raw)
        if let problem = UsernameRules.problem(handle) { throw FriendsError.rejected(problem) }
        if people.contains(where: { $0.username == handle }) { throw FriendsError.rejected("That username is taken.") }
        username = handle
        return handle
    }

    func search(_ query: String) async throws -> [FriendSearchResult] {
        let q = UsernameRules.clean(query)
        guard q.count >= 2 else { return [] }
        return people.filter { $0.username?.hasPrefix(q) == true }.map { person in
            FriendSearchResult(username: person.username!, firstName: person.firstName, status: status(of: person.username!))
        }
    }

    func request(_ handle: String) async throws -> FriendStatus {
        guard let person = people.first(where: { $0.username == handle }) else { throw FriendsError.rejected("No one has that username.") }
        if let row = incoming.first(where: { $0.username == handle }) {
            try await accept(row.id)
            return .friends
        }
        let current = status(of: handle)
        guard current == .none else { return current }
        outgoing.append(FriendRequestRow(id: nextID, username: handle, firstName: person.firstName))
        nextID += 1
        return .requested
    }

    func accept(_ requestID: Int) async throws {
        guard let row = incoming.first(where: { $0.id == requestID }) else { throw FriendsError.rejected("That request is gone.") }
        incoming.removeAll { $0.id == requestID }
        friends.append(row.person)
    }

    func removeRequest(_ requestID: Int) async throws {
        incoming.removeAll { $0.id == requestID }
        outgoing.removeAll { $0.id == requestID }
    }

    func unfriend(_ handle: String) async throws {
        friends.removeAll { $0.username == handle }
    }

    func inviteURL() async throws -> URL { URL(string: "https://plandit.app/f/fakeInviteToken1234567")! }

    func newInviteURL() async throws -> URL { URL(string: "https://plandit.app/f/fakeInviteToken7654321")! }

    func acceptInvite(_ token: String) async throws -> FriendPerson {
        let grace = FriendPerson(username: "grace.lee", firstName: "Grace")
        if !friends.contains(grace) { friends.append(grace) }
        return grace
    }

    private func status(of handle: String) -> FriendStatus {
        if friends.contains(where: { $0.username == handle }) { return .friends }
        if outgoing.contains(where: { $0.username == handle }) { return .requested }
        if incoming.contains(where: { $0.username == handle }) { return .incoming }
        return .none
    }
}
#endif
