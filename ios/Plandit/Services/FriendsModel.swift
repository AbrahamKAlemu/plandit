import Foundation
import Observation

/// One account's friends: its username, friends and requests, and the actions on them. Nil in the
/// environment for a local-only account (no server), where the screens say friends need an account.
@Observable @MainActor
final class FriendsModel {
    private let service: any FriendsServing
    private(set) var overview: FriendsOverview = .empty
    private(set) var hasLoaded = false
    /// The last thing that went wrong, in words for the screen; cleared by the next action.
    var errorMessage: String?

    init(service: any FriendsServing) {
        self.service = service
    }

    var username: String? { overview.username }

    func refresh() async {
        do {
            overview = try await service.overview()
            hasLoaded = true
            errorMessage = nil
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    /// Chooses (or changes) the username. Returns the error message, or nil when it worked.
    @discardableResult
    func setUsername(_ raw: String) async -> String? {
        let handle = UsernameRules.clean(raw)
        if let problem = UsernameRules.problem(handle) { return problem }
        do {
            let saved = try await service.setUsername(handle)
            overview.username = saved
            return nil
        } catch {
            return Self.message(for: error)
        }
    }

    func search(_ query: String) async -> [FriendSearchResult] {
        guard UsernameRules.clean(query).count >= 2 else { return [] }
        do {
            return try await service.search(query)
        } catch {
            errorMessage = Self.message(for: error)
            return []
        }
    }

    func request(_ username: String) async -> FriendStatus? {
        await act { try await self.service.request(username) }
    }

    func accept(_ row: FriendRequestRow) async {
        _ = await act { try await self.service.accept(row.id) }
    }

    func decline(_ row: FriendRequestRow) async {
        _ = await act { try await self.service.removeRequest(row.id) }
    }

    func unfriend(_ person: FriendPerson) async {
        guard let username = person.username else { return }
        _ = await act { try await self.service.unfriend(username) }
    }

    func inviteURL() async -> URL? {
        do { return try await service.inviteURL() } catch {
            errorMessage = Self.message(for: error)
            return nil
        }
    }

    func newInviteURL() async -> URL? {
        do { return try await service.newInviteURL() } catch {
            errorMessage = Self.message(for: error)
            return nil
        }
    }

    /// Accepts the friend invite link in `text`. Returns who you're now friends with.
    func acceptInvite(in text: String) async -> FriendPerson? {
        guard let token = FriendInviteLink.token(in: text) else {
            errorMessage = "Paste a friend invite link, like plandit.app/f/…"
            return nil
        }
        return await act { try await self.service.acceptInvite(token) }
    }

    /// Runs an action, then reloads the overview so every list agrees with the server.
    private func act<T>(_ action: @escaping () async throws -> T) async -> T? {
        errorMessage = nil
        do {
            let result = try await action()
            await refresh()
            return result
        } catch {
            errorMessage = Self.message(for: error)
            return nil
        }
    }

    static func message(for error: Error) -> String {
        if let friends = error as? FriendsError, let text = friends.errorDescription { return text }
        return "Something went wrong. Try again."
    }
}
