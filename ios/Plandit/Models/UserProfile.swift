import Foundation

struct UserProfile: Codable, Equatable {
    var name: String
    var school: String
    var homeBase: String
    var defaultBudget: Double
    var travelModes: String
    /// Kinds of places the person likes (onboarding's picker, or Profile → Favorites).
    var favoriteCategories: [PlaceCategory] = []
    var favoriteDrinks: [Drink] = []

    var initial: String { String(name.trimmingCharacters(in: .whitespaces).prefix(1)) }

    /// How the planner is allowed to move you between stops.
    static let travelOptions = ["Walk only", "Walk + subway", "Walk + subway + bus"]

    /// Categories suggestions lean toward: the kinds of places picked, plus where the drinks are
    /// (coffee, tea, matcha and boba at cafés; bars at nightlife spots).
    var likedCategories: Set<PlaceCategory> {
        Set(favoriteCategories).union(favoriteDrinks.map(\.category))
    }

    var hasPreferences: Bool { !favoriteCategories.isEmpty || !favoriteDrinks.isEmpty }
}

/// Drinks a person likes, for the onboarding picker.
enum Drink: String, Codable, CaseIterable, Identifiable, Sendable {
    case coffee, tea, matcha, boba, juice, bars

    var id: String { rawValue }

    var label: String {
        switch self {
        case .coffee: "Coffee"
        case .tea: "Tea"
        case .matcha: "Matcha"
        case .boba: "Boba"
        case .juice: "Juice & smoothies"
        case .bars: "Bars & cocktails"
        }
    }

    /// Where you'd usually get it.
    var category: PlaceCategory { self == .bars ? .nightlife : .coffee }
}

extension UserProfile {
    private enum CodingKeys: String, CodingKey {
        case name, school, homeBase, defaultBudget, travelModes, favoriteCategories, favoriteDrinks
    }

    /// Profiles saved before favorites existed still load; a value a newer build added is skipped.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        school = try c.decode(String.self, forKey: .school)
        homeBase = try c.decode(String.self, forKey: .homeBase)
        defaultBudget = try c.decode(Double.self, forKey: .defaultBudget)
        travelModes = try c.decode(String.self, forKey: .travelModes)
        favoriteCategories = (try c.decodeIfPresent([String].self, forKey: .favoriteCategories) ?? []).compactMap(PlaceCategory.init(rawValue:))
        favoriteDrinks = (try c.decodeIfPresent([String].self, forKey: .favoriteDrinks) ?? []).compactMap(Drink.init(rawValue:))
    }
}

struct UserStats: Codable, Equatable {
    var plansCompleted: Int
    var neighborhoodsExplored: Int
    var placesSaved: Int

    static let empty = UserStats(plansCompleted: 0, neighborhoodsExplored: 0, placesSaved: 0)

    /// Real numbers from what the person actually did.
    /// - plans completed: every past plan
    /// - neighborhoods explored: distinct non-empty neighborhoods among places in completed plans
    /// - places saved: every saved post
    static func compute(pastPlans: [PastPlan], visited: [Place], placesSaved: Int) -> UserStats {
        // "Chelsea" and "chelsea " are one neighborhood.
        let neighborhoods = Set(visited.map { $0.neighborhood.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty })
        return UserStats(plansCompleted: pastPlans.count, neighborhoodsExplored: neighborhoods.count, placesSaved: placesSaved)
    }
}

struct PastPlan: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var date: Date
    var stopCount: Int
    var cost: Double
    /// Recorded at rollover since accounts began; absent in older files.
    var budget: Double?
    var walkingMiles: Double?
    /// Subway and bus fares included in `cost`. Recorded at rollover since 1.0.1; absent in older files.
    var fares: Double?
}
