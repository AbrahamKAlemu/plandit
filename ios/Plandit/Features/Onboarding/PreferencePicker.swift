import SwiftUI

/// What a person likes: kinds of places, drinks and a budget. Used in the first-run tutorial and
/// in Profile → Favorites. Suggestions lean toward these (`PlanSuggester.favorites`); the budget is
/// the planner's default (`UserProfile.defaultBudget`).
struct PreferencePicker: View {
    @Binding var categories: [PlaceCategory]
    @Binding var drinks: [Drink]
    @Binding var budget: Double
    /// Off in Profile, where the budget has its own row.
    var showsBudget = true

    /// The same range as Profile's Default budget.
    static let budgetRange: ClosedRange<Double> = 10...300

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            if showsBudget {
            section("Budget for a day", detail: "Per person, including subway fares. You can change it for any plan.") {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(budget.wholeDollarsText)
                        .font(.pageHeading)
                        .foregroundStyle(.ink)
                        .contentTransition(.numericText())
                        .accessibilityHidden(true)
                    Slider(value: $budget, in: Self.budgetRange, step: 5) {
                        Text("Budget for a day")
                    } minimumValueLabel: {
                        Text(Self.budgetRange.lowerBound.wholeDollarsText).font(.metadata).foregroundStyle(.inkMuted)
                    } maximumValueLabel: {
                        Text(Self.budgetRange.upperBound.wholeDollarsText).font(.metadata).foregroundStyle(.inkMuted)
                    }
                    .tint(.emerald)
                    .accessibilityValue("\(budget.wholeDollarsText) per person")
                    .accessibilityIdentifier("prefer-budget")
                }
            }
            }
            section("Places you like", detail: "Pick any. Plans from your saves lean toward these.") {
                FlowLayout(spacing: Space.xs) {
                    ForEach(PlaceCategory.allCases) { category in
                        Chip(title: category.label, icon: category.icon, isSelected: categories.contains(category)) {
                            toggle(category, in: &categories)
                        }
                        .accessibilityIdentifier("prefer-\(category.rawValue)")
                    }
                }
            }

            section("Drinks", detail: "Pick any. Plandit uses these when it suggests stops.") {
                FlowLayout(spacing: Space.xs) {
                    ForEach(Drink.allCases) { drink in
                        Chip(title: drink.label, isSelected: drinks.contains(drink)) {
                            toggle(drink, in: &drinks)
                        }
                        .accessibilityIdentifier("drink-\(drink.rawValue)")
                    }
                }
            }

        }
    }

    private func section<Content: View>(_ title: String, detail: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.cardHeading).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
                Text(detail).font(.metadata).foregroundStyle(.inkMuted).fixedSize(horizontal: false, vertical: true)
            }
            content()
        }
    }

    private func toggle<T: Equatable>(_ value: T, in list: inout [T]) {
        if let index = list.firstIndex(of: value) { list.remove(at: index) } else { list.append(value) }
    }
}

/// Lays children out left to right and wraps to a new line when the row is full, like chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(for: subviews, width: proposal.width ?? .infinity)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(for: subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(for subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if needed > width, !current.indices.isEmpty {
                rows.append(current)
                current = Row()
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}
