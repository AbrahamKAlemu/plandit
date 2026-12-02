import Foundation

/// One signed-in account's store, local file and sync. Built on sign-in, torn down on sign-out.
@MainActor
final class AccountSession {
    let userID: String
    let store: PlanditStore
    let sync: SyncCoordinator?
    /// Bootstrap seeded a brand-new account: the server had no copy and this phone had no file
    /// (`SyncDecision.seedAndPush` or `.seedOffline`). Drives the first-run tutorial (D-1).
    let isNewAccount: Bool
    /// This account's group plans (mode 3); nil without the server (a local-only account).
    private(set) var groups: GroupPlanStore?
    /// This account's friends; nil without the server (a local-only account).
    private(set) var friends: FriendsModel?
    private let storage: SnapshotStore

    init(userID: String, store: PlanditStore, sync: SyncCoordinator?, storage: SnapshotStore, isNewAccount: Bool = false,
         groups: GroupPlanStore? = nil, friends: FriendsModel? = nil) {
        self.userID = userID
        self.store = store
        self.sync = sync
        self.storage = storage
        self.isNewAccount = isNewAccount
        self.groups = groups
        self.friends = friends
    }

    /// `-skipAuth`: the pre-account file with its sample data, no network at all.
    static func local(userID: String) -> AccountSession {
        let store = PlanditStore.load()
        #if DEBUG
        // `-fakeSharing` (or `-fakeSharing fail`): links without the server, for UI tests.
        // `-fakeAnswers` adds friends' fixed answers on the link (`FakeShareAnswers`).
        if let index = CommandLine.arguments.firstIndex(of: "-fakeSharing") {
            let next = CommandLine.arguments.indices.contains(index + 1) ? CommandLine.arguments[index + 1] : ""
            let sharing = FakePlanSharing(fails: next == "fail")
            store.sharing = sharing
            if CommandLine.arguments.contains("-fakeAnswers") {
                store.answerClient = FakeShareAnswers(sharing: sharing)
            }
            // `-fakeRequests` (or `-fakeRequests clash`): "Ask friends what works" links with
            // friends' fixed answers (`FakePlanRequests`).
            if let index = CommandLine.arguments.firstIndex(of: "-fakeRequests") {
                let next = CommandLine.arguments.indices.contains(index + 1) ? CommandLine.arguments[index + 1] : ""
                store.requestClient = FakePlanRequests(sharing: sharing, clashes: next == "clash")
            }
        }
        // `-fakeFriends` (or `-fakeFriends named`, which already has a username): friends without
        // the server (`FakeFriendsService`).
        var friends: FriendsModel?
        if let index = CommandLine.arguments.firstIndex(of: "-fakeFriends") {
            let next = CommandLine.arguments.indices.contains(index + 1) ? CommandLine.arguments[index + 1] : ""
            friends = FriendsModel(service: FakeFriendsService(username: next == "named" ? "you.test" : nil))
        }
        return AccountSession(userID: userID, store: store, sync: nil, storage: .default, friends: friends)
        #else
        return AccountSession(userID: userID, store: store, sync: nil, storage: .default)
        #endif
    }

    #if DEBUG
    /// `-fakeGroupPlans [scenario]` with `-skipAuth`: group plans from `FakeGroupPlanServer`, for UI
    /// tests. Every launch starts from the fake's seed, so the cache an earlier launch left goes first.
    func attachFakeGroupPlans(_ arguments: [String] = CommandLine.arguments, directory: URL = SnapshotStore.directory) async {
        guard groups == nil, let server = await FakeGroupPlanServer.launch(arguments, now: AppClock.now) else { return }
        try? FileManager.default.removeItem(at: GroupPlanStore.cacheURL(for: userID, in: directory))
        // On Today's clock (`-clock`), so "Mark them done" and "Start from now" agree with the card.
        let groups = GroupPlanStore(userID: userID, server: server, directory: directory, now: { AppClock.now })
        groups.history = store
        self.groups = groups
        await groups.refreshList()
    }
    #endif

    /// Sign-in: ask the server for the account's copy and decide between it, the local file and a
    /// fresh seed (see `SyncDecision`). Without an API client the account is local-only.
    ///
    /// Whichever copy wins, the person's own saves from the pre-account file (if it is still there)
    /// are merged in and the file is retired, so they are never lost and never inherited twice.
    static func bootstrap(
        user: AuthUser,
        profileName: String?,
        api: PlanditAPIClient?,
        directory: URL = SnapshotStore.directory,
        legacyStore: SnapshotStore = .default,
        extractor: any PlaceExtracting = FixturePlaceExtractor()
    ) async -> AccountSession {
        let storage = SnapshotStore(url: AccountSeed.storeURL(for: user.id, in: directory))
        let name = (user.fullName ?? profileName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let legacy = AccountSeed.legacySnapshot(in: legacyStore)
        let legacyPosts = legacy.map(AccountSeed.ownPosts) ?? []
        let seed = { AccountSeed.snapshot(legacy: legacy, name: name) }

        guard let api else {
            let snapshot = AccountSeed.merging(legacyPosts, into: storage.load() ?? seed()).snapshot
            let store = PlanditStore(snapshot: snapshot, extractor: extractor, storage: storage)
            store.persistNow()
            store.rollOverIfNeeded()
            AccountSeed.retireLegacyFile(in: legacyStore)
            return AccountSession(userID: user.id, store: store, sync: nil, storage: storage)
        }

        let eventClient = UsageEventClient(api: api)
        let client = SnapshotSyncClient(api: api)
        let stateStore = SyncStateStore.default(in: directory)
        let previous = stateStore.state(for: user.id)
        let remote: Result<RemoteSnapshot?, Error>
        do {
            remote = .success(try await client.fetch())
        } catch {
            remote = .failure(error)
        }

        var snapshot: StoreSnapshot
        var version = previous.version
        var dirty: Bool
        var readOnly = false
        let decision = SyncDecision.initial(hasLocalFile: storage.exists, state: previous, remote: remote)
        switch decision {
        case .adoptServer(let remoteSnapshot):
            version = remoteSnapshot.version
            if let decoded = try? SnapshotStore.decode(remoteSnapshot.data) {
                snapshot = decoded
                dirty = false
            } else {
                // A copy this build cannot read, probably written by a newer one: show what we
                // have, but never push over it.
                snapshot = storage.load() ?? seed()
                dirty = false
                readOnly = true
            }
        case .keepLocalAndPush, .seedAndPush:
            snapshot = storage.load() ?? seed()
            dirty = true
        case .keepLocalOffline:
            if let local = storage.load() {
                snapshot = local
                dirty = previous.dirty
            } else {
                snapshot = seed()
                dirty = true
            }
        case .seedOffline:
            snapshot = seed()
            dirty = true
        }

        if !readOnly {
            let merged = AccountSeed.merging(legacyPosts, into: snapshot)
            snapshot = merged.snapshot
            if merged.added > 0 { dirty = true }
        }

        let store = PlanditStore(snapshot: snapshot, extractor: extractor, storage: storage) { event in
            Task { try? await eventClient.send(event) }
        }
        store.sharing = SharedPlanClient(api: api)
        store.answerClient = ShareAnswersClient(api: api)
        store.requestClient = PlanRequestClient(api: api)
        store.persistNow()
        let sync = SyncCoordinator(userID: user.id, client: client, stateStore: stateStore, store: store)
        sync.start(version: version, dirty: dirty, readOnly: readOnly)
        store.rollOverIfNeeded()
        // Group plans are the server's, not the snapshot's: their own cache file, kept as they are
        // when this account's copy is read-only. A group day that's over is filed into this store.
        let groups = GroupPlanStore(userID: user.id, server: GroupPlanClient(api: api), directory: directory)
        groups.history = store
        if !readOnly {
            // Kept while read-only: a later bootstrap that can sync again will take it.
            AccountSeed.retireLegacyFile(in: legacyStore)
        }
        // Saves made before signing in mean this person has used Plandit already.
        let isNewAccount = decision.seedsNewAccount && legacyPosts.isEmpty
        return AccountSession(userID: user.id, store: store, sync: sync, storage: storage, isNewAccount: isNewAccount, groups: groups,
                              friends: FriendsModel(service: FriendsClient(api: api)))
    }

    /// Detaches the store from the file, the sync and the events API. Idempotent; the session is
    /// unusable afterwards.
    func tearDown() {
        store.close()
        sync?.close()
        groups?.close()
    }

    /// Sign-out: this account's group plans leave the phone, and nothing more is sent (REM-4). An
    /// edit still waiting to be sent is lost; the server's plan stays as it is.
    func forgetGroupPlans() {
        groups?.close()
        groups?.deleteCache()
    }

    /// After the server deleted the account: nothing of it stays on this phone.
    func removeLocalData() {
        tearDown()
        sync?.forget()
        storage.reset()
        groups?.deleteCache()
    }
}

private extension SyncDecision {
    /// Nothing on the server or the phone: a fresh seed. Exhaustive, so a new case has to choose.
    var seedsNewAccount: Bool {
        switch self {
        case .seedAndPush, .seedOffline: true
        case .adoptServer, .keepLocalAndPush, .keepLocalOffline: false
        }
    }
}
