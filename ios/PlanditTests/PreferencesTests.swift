import XCTest
@testable import Plandit

/// Onboarding's preference picker: what the profile keeps and how it's read.
@MainActor final class PreferencesTests: XCTestCase {
    private var profile = SampleData.profile

    func testDrinksCountTowardWhereYouGetThem() {
        profile.favoriteCategories = [.outdoors]
        profile.favoriteDrinks = [.matcha, .bars]
        XCTAssertEqual(profile.likedCategories, [.outdoors, .coffee, .nightlife])
        XCTAssertTrue(profile.hasPreferences)
        XCTAssertFalse(SampleData.profile.hasPreferences)
    }

    func testOldProfilesWithoutFavoritesStillLoad() throws {
        let old = #"{"name":"Sofia","school":"","homeBase":"","defaultBudget":40,"travelModes":"Walk only"}"#
        let decoded = try JSONDecoder().decode(UserProfile.self, from: Data(old.utf8))
        XCTAssertEqual(decoded.name, "Sofia")
        XCTAssertEqual(decoded.defaultBudget, 40)
        XCTAssertEqual(decoded.favoriteCategories, [])
        XCTAssertEqual(decoded.favoriteDrinks, [])
    }

    func testValuesFromANewerBuildAreSkipped() throws {
        let newer = #"{"name":"A","school":"","homeBase":"","defaultBudget":60,"travelModes":"Walk + subway","favoriteCategories":["food","karaoke"],"favoriteDrinks":["boba","kombucha"]}"#
        let decoded = try JSONDecoder().decode(UserProfile.self, from: Data(newer.utf8))
        XCTAssertEqual(decoded.favoriteCategories, [.food])
        XCTAssertEqual(decoded.favoriteDrinks, [.boba])
    }

    func testFavoritesSurviveTheSnapshotRoundTrip() throws {
        profile.favoriteCategories = [.food, .culture]
        profile.favoriteDrinks = [.coffee]
        let data = try JSONEncoder().encode(profile)
        XCTAssertEqual(try JSONDecoder().decode(UserProfile.self, from: data), profile)
    }

    func testTheProfileRowSummarizesFavorites() {
        XCTAssertEqual(ProfileSheet.favoritesSummary(profile), "Not set")
        profile.favoriteCategories = [.food]
        profile.favoriteDrinks = [.matcha]
        XCTAssertEqual(ProfileSheet.favoritesSummary(profile), "Food and Matcha")
        profile.favoriteCategories = [.food, .outdoors, .culture]
        XCTAssertEqual(ProfileSheet.favoritesSummary(profile), "Food, Outdoors and 2 more")
    }
}
