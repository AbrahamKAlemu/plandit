import SwiftUI
import UIKit

/// Profile → Friends: your username, your invite link, search by username, requests and friends.
struct FriendsScreen: View {
    @Environment(FriendsModel.self) private var friends: FriendsModel?

    var body: some View {
        Group {
            if let friends {
                FriendsContent(friends: friends)
            } else {
                ContentUnavailableView(
                    "Friends need an account",
                    image: "Icons/users",
                    description: Text("Sign in with your Plandit account to add friends.")
                )
            }
        }
        .background(Color.canvas)
        .navigationTitle("Friends")
        .navigationBarTitleDisplayMode(.inline)
        // Solid, so section titles don't show through the bar as the list scrolls under it.
        .toolbarBackground(Color.canvas, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }
}

private struct FriendsContent: View {
    let friends: FriendsModel
    @State private var query = ""
    @State private var results: [FriendSearchResult] = []
    @State private var inviteURL: URL?
    @State private var pastedLink = ""
    @State private var addedName: String?
    @State private var isChoosingUsername = false
    @State private var removing: FriendPerson?
    @State private var didCopy = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.lg) {
                usernameSection
                inviteSection
                searchSection
                if !friends.overview.incoming.isEmpty { incomingSection }
                if !friends.overview.outgoing.isEmpty { outgoingSection }
                friendsSection
                if let error = friends.errorMessage {
                    Text(error)
                        .font(.metadata)
                        .foregroundStyle(Color.error)
                        .accessibilityIdentifier("friends-error")
                }
            }
            .padding(Space.lg)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await friends.refresh() }
        .task {
            await friends.refresh()
            inviteURL = await friends.inviteURL()
        }
        .task(id: query) {
            // Wait for a pause in typing before asking the server.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            results = await friends.search(query)
        }
        .sheet(isPresented: $isChoosingUsername) { UsernameSheet(friends: friends) }
        .confirmationDialog(
            "Remove \(removing?.firstName ?? "this friend")?",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible
        ) {
            Button("Remove friend", role: .destructive) {
                guard let person = removing else { return }
                Task { await friends.unfriend(person) }
            }
        } message: {
            Text("You can add each other again later.")
        }
    }

    // MARK: - Username

    private var usernameSection: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            SectionTitle("Your username")
            HStack(spacing: Space.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    if let username = friends.username {
                        Text("@\(username)").font(.cardHeading).foregroundStyle(.ink)
                        Text("Friends find you by this.").font(.metadata).foregroundStyle(.inkMuted)
                    } else {
                        Text("Choose a username").font(.cardHeading).foregroundStyle(.ink)
                        Text("Friends can find you once you have one.").font(.metadata).foregroundStyle(.inkMuted)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("friends-username")
                Spacer(minLength: Space.xs)
                Button(friends.username == nil ? "Choose" : "Change") { isChoosingUsername = true }
                    .buttonStyle(.plain)
                    .outlinedControl()
                    .accessibilityIdentifier("friends-choose-username")
            }
            .planditCard()
        }
    }

    // MARK: - Invite link

    private var inviteSection: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            SectionTitle("Invite friends")
            VStack(alignment: .leading, spacing: Space.sm) {
                Text("Send it only to people you know: anyone who opens it in Plandit becomes your friend. Make a new link to stop the old one.")
                    .font(.metadata)
                    .foregroundStyle(.inkMuted)
                HStack(spacing: Space.sm) {
                    Button {
                        guard let inviteURL else { return }
                        UIPasteboard.general.url = inviteURL
                        didCopy = true
                    } label: {
                        Text(didCopy ? "Copied" : "Copy link")
                    }
                    .buttonStyle(.secondary)
                    .disabled(inviteURL == nil)
                    .accessibilityIdentifier("friends-copy-invite")
                    if let inviteURL {
                        ShareLink(item: inviteURL, message: Text("Be my friend on Plandit so we can plan days together.")) {
                            HStack(spacing: Space.xs) {
                                Icon(.share, size: 18)
                                Text("Send link")
                            }
                        }
                        .buttonStyle(.primary)
                        .accessibilityIdentifier("friends-send-invite")
                    }
                }
                Button("Make a new link") {
                    Task {
                        if let fresh = await friends.newInviteURL() {
                            inviteURL = fresh
                            didCopy = false
                        }
                    }
                }
                .font(.metadata)
                .foregroundStyle(.inkMuted)
                .frame(minHeight: 44)
                .accessibilityHint("Your old link stops working")
                .accessibilityIdentifier("friends-new-invite")
                Hairline()
                Text("Got a friend's link?").font(.label).foregroundStyle(.ink)
                HStack(spacing: Space.sm) {
                    TextField("Paste their invite link", text: $pastedLink)
                        .font(.bodyText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .accessibilityIdentifier("friends-invite-field")
                    Button("Add") {
                        Task {
                            if let person = await friends.acceptInvite(in: pastedLink) {
                                addedName = person.firstName.isEmpty ? person.displayName : person.firstName
                                pastedLink = ""
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .outlinedControl(isActive: !pastedLink.isEmpty)
                    .disabled(pastedLink.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("friends-invite-add")
                }
                if let addedName {
                    Text("You and \(addedName) are friends now.")
                        .font(.metadata)
                        .foregroundStyle(.emeraldDeep)
                        .accessibilityIdentifier("friends-invite-added")
                }
            }
            .planditCard()
        }
    }

    // MARK: - Search

    private var searchSection: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            SectionTitle("Find by username")
            VStack(alignment: .leading, spacing: Space.sm) {
                HStack(spacing: Space.xs) {
                    Text("@").font(.bodyText).foregroundStyle(.inkMuted)
                    TextField("username", text: $query)
                        .font(.bodyText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityLabel("Search by username")
                        .accessibilityIdentifier("friends-search")
                }
                ForEach(results) { result in
                    Hairline()
                    HStack(spacing: Space.sm) {
                        personLabel(FriendPerson(username: result.username, firstName: result.firstName))
                        Spacer(minLength: Space.xs)
                        searchAction(result)
                    }
                }
                if UsernameRules.clean(query).count >= 2, results.isEmpty {
                    Text("No one with a username starting with that.")
                        .font(.metadata)
                        .foregroundStyle(.inkMuted)
                }
            }
            .planditCard()
        }
    }

    @ViewBuilder private func searchAction(_ result: FriendSearchResult) -> some View {
        switch result.status {
        case .none:
            Button("Add") { Task { await send(result) } }
                .buttonStyle(.plain)
                .outlinedControl(isActive: true)
                .accessibilityLabel("Add \(result.firstName.isEmpty ? result.username : result.firstName)")
                .accessibilityIdentifier("friends-add-\(result.username)")
        case .incoming:
            Button("Accept") { Task { await send(result) } }
                .buttonStyle(.plain)
                .outlinedControl(isActive: true)
                .accessibilityIdentifier("friends-add-\(result.username)")
        case .requested:
            Text("Requested").font(.label).foregroundStyle(.inkMuted)
                .accessibilityIdentifier("friends-status-\(result.username)")
        case .friends:
            Text("Friends").font(.label).foregroundStyle(.emeraldDeep)
                .accessibilityIdentifier("friends-status-\(result.username)")
        }
    }

    private func send(_ result: FriendSearchResult) async {
        guard let status = await friends.request(result.username) else { return }
        if let index = results.firstIndex(where: { $0.id == result.id }) { results[index].status = status }
    }

    // MARK: - Requests and friends

    private var incomingSection: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            SectionTitle("Requests")
            VStack(spacing: Space.sm) {
                ForEach(friends.overview.incoming) { row in
                    HStack(spacing: Space.sm) {
                        personLabel(row.person)
                        Spacer(minLength: Space.xs)
                        Button("Decline") { Task { await friends.decline(row) } }
                            .buttonStyle(.plain)
                            .outlinedControl()
                            .accessibilityIdentifier("friends-decline-\(row.id)")
                        Button("Accept") { Task { await friends.accept(row) } }
                            .buttonStyle(.plain)
                            .outlinedControl(isActive: true)
                            .accessibilityIdentifier("friends-accept-\(row.id)")
                    }
                }
            }
            .planditCard()
        }
    }

    private var outgoingSection: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            SectionTitle("Sent")
            VStack(spacing: Space.sm) {
                ForEach(friends.overview.outgoing) { row in
                    HStack(spacing: Space.sm) {
                        personLabel(row.person)
                        Spacer(minLength: Space.xs)
                        Button("Cancel") { Task { await friends.decline(row) } }
                            .buttonStyle(.plain)
                            .outlinedControl()
                            .accessibilityIdentifier("friends-cancel-\(row.id)")
                    }
                }
            }
            .planditCard()
        }
    }

    private var friendsSection: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            SectionTitle(friends.overview.friends.isEmpty ? "Friends" : "Friends (\(friends.overview.friends.count))")
            VStack(alignment: .leading, spacing: Space.sm) {
                if friends.overview.friends.isEmpty {
                    Text(friends.hasLoaded ? "No friends yet. Send your link or find them by username." : "Loading…")
                        .font(.metadata)
                        .foregroundStyle(.inkMuted)
                        .accessibilityIdentifier("friends-empty")
                }
                ForEach(friends.overview.friends, id: \.self) { person in
                    HStack(spacing: Space.sm) {
                        personLabel(person)
                        Spacer(minLength: Space.xs)
                        if person.username != nil {
                            Button("Remove") { removing = person }
                                .buttonStyle(.plain)
                                .outlinedControl()
                                .accessibilityLabel("Remove \(person.firstName)")
                                .accessibilityIdentifier("friends-remove-\(person.username ?? "")")
                        }
                    }
                }
            }
            .planditCard()
        }
    }

    private func personLabel(_ person: FriendPerson) -> some View {
        HStack(spacing: Space.sm) {
            Text(person.firstName.first.map { String($0).uppercased() } ?? "@")
                .font(.label)
                .foregroundStyle(.onInk)
                .frame(width: 32, height: 32)
                .background(Color.ink, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(person.firstName.isEmpty ? "No name" : person.firstName).font(.bodyText).foregroundStyle(.ink)
                if let username = person.username {
                    Text("@\(username)").font(.metadata).foregroundStyle(.inkMuted)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Choose or change the username, with the rules checked as you type.
struct UsernameSheet: View {
    let friends: FriendsModel
    var onSaved: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var errorMessage: String?
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            UsernameForm(text: $text, errorMessage: errorMessage)
                .padding(Space.lg)
                .frame(maxHeight: .infinity, alignment: .top)
                .background(Color.canvas)
                .navigationTitle("Username")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            Task {
                                isSaving = true
                                errorMessage = await friends.setUsername(text)
                                isSaving = false
                                if errorMessage == nil {
                                    onSaved?()
                                    dismiss()
                                }
                            }
                        }
                        .disabled(isSaving || UsernameRules.problem(UsernameRules.clean(text)) != nil)
                        .accessibilityIdentifier("username-save")
                    }
                }
        }
        .presentationDetents([.medium])
        .onAppear { text = friends.username ?? "" }
    }
}

/// The username field and its live hint, shared by the sheet and the tutorial step.
struct UsernameForm: View {
    @Binding var text: String
    var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.xs) {
                Text("@").font(.bodyText).foregroundStyle(.inkMuted)
                TextField("username", text: $text)
                    .font(.bodyText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textContentType(.username)
                    .accessibilityLabel("Username")
                    .accessibilityIdentifier("username-field")
            }
            .padding(Space.sm)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Color.border))
            Text(errorMessage ?? hint)
                .font(.metadata)
                .foregroundStyle(errorMessage != nil ? Color.error : Color.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("username-hint")
        }
    }

    private var hint: String {
        let handle = UsernameRules.clean(text)
        if handle.isEmpty { return "3 to 20 letters, numbers, dots or underscores. Friends find you by it." }
        return UsernameRules.problem(handle) ?? "Looks good."
    }
}
