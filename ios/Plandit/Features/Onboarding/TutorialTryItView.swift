import SwiftUI
import UIKit

/// How the first-run tutorial ended.
enum TutorialOutcome: Equatable {
    /// Saved a place and added it to today's plan: open Today.
    case addedToToday
    /// Saved a place that still needs the person (a pick, or more to go on): open it in Saved.
    case saved(UUID)
    /// Saved a place and chose not to add it now: open Saved.
    case savedOnly
    /// "Not now": the tutorial isn't finished and comes back at the next launch.
    case later
}

/// The tutorial's last step (D-1): one real action. Paste a link to a place, Plandit finds it, then
/// add it to today's plan. The tutorial only counts as finished once a place is saved.
struct TutorialTryItView: View {
    let store: PlanditStore
    let onDone: (TutorialOutcome) -> Void
    @State private var text = ""
    @State private var postID: UUID?
    @State private var errorMessage: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.lg) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Last step")
                        .font(.label)
                        .foregroundStyle(.inkMuted)
                    Text(title)
                        .font(.pageHeading)
                        .foregroundStyle(.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("tutorial-try-title")
                    Text(subtitle)
                        .font(.bodyText)
                        .foregroundStyle(.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let postID, let post = store.post(id: postID) {
                    result(post)
                } else {
                    linkForm
                }
            }
            .frame(maxWidth: ContentWidth.column, alignment: .leading)
            .padding(Space.lg)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var title: String {
        guard let postID, let post = store.post(id: postID) else { return "Save your first place" }
        if post.isMappable, let place = post.place { return "Found \(place.name)" }
        if post.status == .processing { return "Finding the place…" }
        return "Saved. One more thing"
    }

    private var subtitle: String {
        guard let postID, let post = store.post(id: postID) else {
            return "Paste a link to a TikTok or Instagram post of a place you want to go. Plandit finds the place for you."
        }
        if post.isMappable { return "Add it to today's plan to see it on the map." }
        if post.status == .processing { return "This usually takes a few seconds." }
        return "Plandit needs your help to pick the right place. You'll do it in Saved."
    }

    // MARK: - Before saving

    private var linkForm: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            TextField("Paste a link", text: $text, axis: .vertical)
                .font(.bodyText)
                .lineLimit(1...3)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .focused($isFocused)
                .padding(Space.sm)
                .background(Color.surface, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Color.border))
                .accessibilityIdentifier("tutorial-link")
            if let errorMessage {
                Text(errorMessage)
                    .font(.metadata)
                    .foregroundStyle(Color.error)
                    .accessibilityIdentifier("tutorial-link-error")
            }
            HStack(spacing: Space.sm) {
                Button {
                    if let pasted = UIPasteboard.general.string { text = pasted }
                } label: {
                    HStack(spacing: Space.xs) {
                        Icon(.clipboardPaste, size: 18)
                        Text("Paste")
                    }
                }
                .buttonStyle(.secondary)
                .accessibilityIdentifier("tutorial-paste")
                Button("Save place", action: save)
                    .buttonStyle(.primary)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("tutorial-save")
            }
            Button("Not now") { onDone(.later) }
                .font(.label)
                .foregroundStyle(.inkMuted)
                .frame(maxWidth: .infinity, minHeight: 44)
                .accessibilityHint("The tour comes back next time you open Plandit")
                .accessibilityIdentifier("tutorial-later")
        }
    }

    private func save() {
        errorMessage = nil
        if InviteLink.token(in: text) != nil {
            errorMessage = "That's an invite to a group plan. Finish the tour, then open it again to join."
            return
        }
        guard let url = LinkParser.firstWebURL(in: text) else {
            errorMessage = "Paste a link to a TikTok or an Instagram post or Reel."
            return
        }
        do {
            isFocused = false
            let id = try store.save(url: url, sharedText: text)
            withAnimation(.snappy) { postID = id }
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? "We couldn't save that link. Try again."
        }
    }

    // MARK: - After saving

    @ViewBuilder private func result(_ post: SavedPost) -> some View {
        if post.isMappable, let place = post.place {
            VStack(alignment: .leading, spacing: Space.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(place.name).font(.cardHeading).foregroundStyle(.ink)
                    Text([place.category.label, place.neighborhood].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.metadata)
                        .foregroundStyle(.inkMuted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .planditCard()
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("tutorial-found-place")
                Button("Add to today's plan") {
                    store.addToToday(post.id)
                    onDone(.addedToToday)
                }
                .buttonStyle(.primary)
                .accessibilityIdentifier("tutorial-add-to-today")
                Button("Not today") { onDone(.savedOnly) }
                    .font(.label)
                    .foregroundStyle(.inkMuted)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityHint("It stays in Saved")
                    .accessibilityIdentifier("tutorial-not-today")
            }
        } else if post.status == .processing {
            HStack(spacing: Space.sm) {
                ProgressView()
                Text("Finding the place…").font(.bodyText).foregroundStyle(.ink)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .planditCard()
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("tutorial-finding")
        } else {
            Button("Open it in Saved") { onDone(.saved(post.id)) }
                .buttonStyle(.primary)
                .accessibilityIdentifier("tutorial-open-saved")
        }
    }
}
