import SwiftUI

/// The tutorial's username step, for a new account: friends find you by it. Continue saves it;
/// "Skip for now" leaves it for Profile → Friends.
struct TutorialUsernameView: View {
    let friends: FriendsModel
    let onNext: () -> Void
    @State private var text = ""
    @State private var errorMessage: String?
    @State private var isSaving = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.lg) {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text("Pick a username")
                            .font(.pageHeading)
                            .foregroundStyle(.ink)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("tutorial-username-title")
                        Text("Friends find you by it to plan days together. You can change it in Profile → Friends.")
                            .font(.bodyText)
                            .foregroundStyle(.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    UsernameForm(text: $text, errorMessage: errorMessage)
                }
                .frame(maxWidth: ContentWidth.column, alignment: .leading)
                .padding(Space.lg)
                .frame(maxWidth: .infinity)
            }
            VStack(spacing: Space.xs) {
                Button {
                    Task {
                        isSaving = true
                        errorMessage = await friends.setUsername(text)
                        isSaving = false
                        if errorMessage == nil { onNext() }
                    }
                } label: {
                    HStack(spacing: Space.xs) {
                        if isSaving { ProgressView().controlSize(.small) }
                        Text("Continue")
                    }
                }
                .buttonStyle(.primary)
                .disabled(isSaving || UsernameRules.problem(UsernameRules.clean(text)) != nil)
                .accessibilityIdentifier("tutorial-username-continue")
                Button("Skip for now", action: onNext)
                    .font(.label)
                    .foregroundStyle(.inkMuted)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityIdentifier("tutorial-username-skip")
            }
            .frame(maxWidth: ContentWidth.column)
            .padding(.horizontal, Space.lg)
            .padding(.bottom, Space.md)
        }
    }
}
