import SwiftUI

/// The tutorial's step before the last: what the person likes (places, drinks, budget). Continue
/// saves it to the profile; Skip this leaves the profile as it was. Both go on to saving a place.
struct TutorialPreferencesView: View {
    let store: PlanditStore
    let onNext: () -> Void
    @State private var categories: [PlaceCategory] = []
    @State private var drinks: [Drink] = []
    @State private var budget: Double = 60
    @State private var didLoad = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.lg) {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text("What do you like?")
                            .font(.pageHeading)
                            .foregroundStyle(.ink)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("tutorial-preferences-title")
                        Text("A few taps so your plans fit you. You can change these in Profile.")
                            .font(.bodyText)
                            .foregroundStyle(.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    PreferencePicker(categories: $categories, drinks: $drinks, budget: $budget)
                }
                .frame(maxWidth: ContentWidth.column, alignment: .leading)
                .padding(Space.lg)
                .frame(maxWidth: .infinity)
            }
            VStack(spacing: Space.xs) {
                Button("Continue") {
                    store.updateProfile { profile in
                        profile.favoriteCategories = categories
                        profile.favoriteDrinks = drinks
                        profile.defaultBudget = budget
                    }
                    onNext()
                }
                .buttonStyle(.primary)
                .accessibilityIdentifier("tutorial-preferences-continue")
                Button("Skip this", action: onNext)
                    .font(.label)
                    .foregroundStyle(.inkMuted)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityIdentifier("tutorial-preferences-skip")
            }
            .frame(maxWidth: ContentWidth.column)
            .padding(.horizontal, Space.lg)
            .padding(.bottom, Space.md)
        }
        .onAppear {
            guard !didLoad else { return }
            didLoad = true
            categories = store.profile.favoriteCategories
            drinks = store.profile.favoriteDrinks
            budget = min(max(store.profile.defaultBudget, PreferencePicker.budgetRange.lowerBound), PreferencePicker.budgetRange.upperBound)
        }
    }
}
