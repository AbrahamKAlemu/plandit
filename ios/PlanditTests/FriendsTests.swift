import XCTest
@testable import Plandit

/// Friends: usernames, invite links, the API client and the model the screens use.
@MainActor final class FriendsTests: XCTestCase {
    // MARK: - Username rules (the server's, so the app can say what's wrong first)

    func testUsernameRulesMatchTheServer() {
        let cases: [(String, Bool)] = [
            ("sofia", true), ("sofia.m_2", true), ("ab", false), (String(repeating: "x", count: 21), false),
            ("_sofia", false), ("sofia.", false), ("so..fia", false), ("so fia", false), ("Sofía", false),
        ]
        for (raw, ok) in cases {
            XCTAssertEqual(UsernameRules.problem(UsernameRules.clean(raw)) == nil, ok, raw)
        }
        XCTAssertEqual(UsernameRules.clean("  @Sofia.M "), "sofia.m")
    }

    // MARK: - Invite links

    func testInviteLinksAreFoundInPastedText() {
        let token = "AbC_def-1234567890xyzQ"
        XCTAssertEqual(FriendInviteLink.token(in: "Be my friend https://plandit.app/f/\(token)"), token)
        XCTAssertEqual(FriendInviteLink.token(in: "https://plandit-api.onrender.com/f/\(token)"), token)
        XCTAssertEqual(FriendInviteLink.token(in: "https://www.plandit.app/f/\(token)/"), token)
        XCTAssertNil(FriendInviteLink.token(in: "https://example.com/f/\(token)"), "only Plandit's hosts")
        XCTAssertNil(FriendInviteLink.token(in: "https://plandit.app/p/\(token)"), "a plan link isn't an invite")
        XCTAssertNil(FriendInviteLink.token(in: "https://plandit.app/f/short"))
        XCTAssertNil(FriendInviteLink.token(in: "no link here"))
    }

    func testDisplayNames() {
        XCTAssertEqual(FriendPerson(username: "sofia.m", firstName: "Sofia").displayName, "Sofia (@sofia.m)")
        XCTAssertEqual(FriendPerson(username: "sofia.m", firstName: "").displayName, "@sofia.m")
        XCTAssertEqual(FriendPerson(username: nil, firstName: "Grace").displayName, "Grace")
        XCTAssertEqual(FriendPerson(username: nil, firstName: "").displayName, "A friend")
    }

    // MARK: - Client (the server's JSON shapes)

    private func client(_ handler: @escaping FakeTransport.Handler) -> (FriendsClient, FakeTransport) {
        let transport = FakeTransport(handler)
        let api = PlanditAPIClient(baseURL: URL(string: "https://api.example")!, userID: "user-1", tokenProvider: FakeTokenProvider(), transport: transport)
        return (FriendsClient(api: api), transport)
    }

    func testTheOverviewDecodesTheServersShape() async throws {
        let body = #"{"username":"eldad.t","friends":[{"username":"amara_o","firstName":"Amara"},{"username":null,"firstName":"Grace"}],"incoming":[{"id":4,"username":"sofia.m","firstName":"Sofia"}],"outgoing":[]}"#
        let (client, transport) = client { _ in (200, Data(body.utf8)) }
        let overview = try await client.overview()
        XCTAssertEqual(overview.username, "eldad.t")
        XCTAssertEqual(overview.friends, [FriendPerson(username: "amara_o", firstName: "Amara"), FriendPerson(username: nil, firstName: "Grace")])
        XCTAssertEqual(overview.incoming.first?.id, 4)
        XCTAssertEqual(transport.requests.first?.url?.absoluteString, "https://api.example/api/friends/")
    }

    func testRequestsSendTheUsernameAndReadTheStatus() async throws {
        let (client, transport) = client { _ in (201, Data(#"{"status":"requested"}"#.utf8)) }
        let status = try await client.request("amara_o")
        XCTAssertEqual(status, .requested)
        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://api.example/api/friends/requests/")
        let sent = try JSONSerialization.jsonObject(with: try XCTUnwrap(request.httpBody)) as? [String: String]
        XCTAssertEqual(sent, ["username": "amara_o"])
    }

    func testTheServersMessageIsShownForATakenUsername() async {
        let (client, _) = client { _ in (409, Data(#"{"detail":"That username is taken."}"#.utf8)) }
        do {
            _ = try await client.setUsername("sofia.m")
            XCTFail("should throw")
        } catch {
            XCTAssertEqual(error as? FriendsError, .rejected("That username is taken."))
        }
    }

    func testSearchEscapesTheQuery() async throws {
        let (client, transport) = client { _ in (200, Data(#"{"results":[{"username":"sofia.m","firstName":"Sofia","status":"incoming"}]}"#.utf8)) }
        let results = try await client.search("so&fia")
        XCTAssertEqual(results.first?.status, .incoming)
        XCTAssertEqual(transport.requests.first?.url?.query, "q=so%26fia")
    }

    func testDecliningAGoneRequestIsFine() async throws {
        let (client, _) = client { _ in (404, Data()) }
        try await client.removeRequest(3)
        try await client.unfriend("someone")
    }

    // MARK: - Model (with the fake service the UI tests use)

    func testTheModelRequestsAcceptsAndUnfriends() async {
        let model = FriendsModel(service: FakeFriendsService())
        await model.refresh()
        XCTAssertTrue(model.hasLoaded)
        XCTAssertNil(model.username)
        XCTAssertEqual(model.overview.incoming.map(\.username), ["sofia.m"])

        let status = await model.request("amara_o")
        XCTAssertEqual(status, .requested)
        XCTAssertEqual(model.overview.outgoing.map(\.username), ["amara_o"])

        await model.accept(model.overview.incoming[0])
        XCTAssertTrue(model.overview.friends.contains(FriendPerson(username: "sofia.m", firstName: "Sofia")))
        XCTAssertTrue(model.overview.incoming.isEmpty)

        await model.unfriend(FriendPerson(username: "sofia.m", firstName: "Sofia"))
        XCTAssertFalse(model.overview.friends.contains { $0.username == "sofia.m" })
    }

    func testAskingSomeoneWhoAskedYouMakesFriends() async {
        let model = FriendsModel(service: FakeFriendsService())
        await model.refresh()
        let status = await model.request("sofia.m")
        XCTAssertEqual(status, .friends)
        XCTAssertTrue(model.overview.incoming.isEmpty)
    }

    func testUsernamesAreCheckedBeforeAsking() async {
        let model = FriendsModel(service: FakeFriendsService())
        let bad = await model.setUsername("a")
        XCTAssertEqual(bad, "Use 3 to 20 characters.")
        let taken = await model.setUsername("sofia.m")
        XCTAssertEqual(taken, "That username is taken.")
        let ok = await model.setUsername("@Eldad.T")
        XCTAssertNil(ok)
        XCTAssertEqual(model.username, "eldad.t")
    }

    func testPastingAnInviteLinkMakesFriends() async {
        let model = FriendsModel(service: FakeFriendsService())
        let nobody = await model.acceptInvite(in: "not a link")
        XCTAssertNil(nobody)
        XCTAssertEqual(model.errorMessage, "Paste a friend invite link, like plandit.app/f/…")
        let person = await model.acceptInvite(in: "https://plandit.app/f/fakeInviteToken1234567")
        XCTAssertEqual(person?.firstName, "Grace")
        XCTAssertTrue(model.overview.friends.contains { $0.username == "grace.lee" })
        XCTAssertNil(model.errorMessage)
    }

    func testANewInviteLinkReplacesTheOld() async {
        let model = FriendsModel(service: FakeFriendsService())
        let first = await model.inviteURL()
        let second = await model.newInviteURL()
        XCTAssertNotNil(first)
        XCTAssertNotEqual(first, second)
    }
}
