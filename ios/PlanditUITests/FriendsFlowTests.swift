import XCTest

/// Friends, tapped through like a user. `-fakeFriends` stands in for the server: Sofia already asked
/// you, Andre is a friend, Amara and Grace can be found, and any invite link adds Grace.
final class FriendsFlowTests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    @MainActor private func launch(_ extra: [String] = ["-fakeFriends"]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-skipAuth", "-resetData", "-startTab", "profile", "-startDetent", "large"] + extra
        app.launch()
        return app
    }

    @MainActor private func openFriends(_ app: XCUIApplication) {
        let row = app.buttons.containing(NSPredicate(format: "label BEGINSWITH 'Friends'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        UITestScrolling.scrollIntoView(row, in: app)
        row.tap()
        XCTAssertTrue(app.navigationBars["Friends"].waitForExistence(timeout: 5))
    }

    @MainActor func testChoosingAUsername() {
        let app = launch()
        openFriends(app)
        XCTAssertTrue(app.staticTexts["Choose a username"].waitForExistence(timeout: 5))
        app.buttons["friends-choose-username"].tap()

        let field = app.textFields["username-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap()
        field.typeText("a")
        XCTAssertEqual(app.staticTexts["username-hint"].label, "Use 3 to 20 characters.")
        XCTAssertFalse(app.buttons["username-save"].isEnabled)
        field.clearAndType("sofia.m")
        app.buttons["username-save"].tap()
        XCTAssertTrue(app.staticTexts["That username is taken."].waitForExistence(timeout: 3), "the server's word on taken names")

        field.clearAndType("Eldad.T")
        app.buttons["username-save"].tap()
        XCTAssertTrue(app.staticTexts["@eldad.t"].waitForExistence(timeout: 5))
    }

    @MainActor func testFindingAddingAcceptingAndRemoving() {
        let app = launch()
        openFriends(app)

        // A request waiting: accept Sofia.
        let accept = app.buttons["friends-accept-1"]
        XCTAssertTrue(accept.waitForExistence(timeout: 5))
        UITestScrolling.scrollIntoView(accept, in: app)
        accept.tap()
        XCTAssertTrue(app.buttons["friends-remove-sofia.m"].waitForExistence(timeout: 5), "Sofia is a friend now")
        XCTAssertFalse(app.buttons["friends-accept-1"].exists)

        // Find Amara by username and ask.
        let search = app.textFields["friends-search"]
        UITestScrolling.scrollIntoView(search, in: app)
        search.tap()
        search.typeText("am")
        let add = app.buttons["friends-add-amara_o"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        XCTAssertTrue(app.staticTexts["friends-status-amara_o"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["friends-status-amara_o"].label, "Requested")

        // Remove Andre, with a confirmation.
        let remove = app.buttons["friends-remove-andre.t"]
        UITestScrolling.scrollIntoView(remove, in: app)
        remove.tap()
        let confirm = app.buttons["Remove friend"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        confirm.tap()
        XCTAssertTrue(app.buttons["friends-remove-andre.t"].waitForNonExistence(timeout: 5))
    }

    @MainActor func testPastingAFriendsInviteLink() {
        let app = launch()
        openFriends(app)
        XCTAssertTrue(app.buttons["friends-send-invite"].waitForExistence(timeout: 5), "your own link to send")

        let field = app.textFields["friends-invite-field"]
        UITestScrolling.scrollIntoView(field, in: app)
        field.tap()
        field.typeText("https://plandit.app/f/fakeInviteToken1234567")
        app.buttons["friends-invite-add"].tap()
        let added = app.staticTexts["friends-invite-added"]
        XCTAssertTrue(added.waitForExistence(timeout: 5))
        XCTAssertEqual(added.label, "You and Grace are friends now.")
    }

    @MainActor func testWithoutAnAccountFriendsSaySo() {
        let app = launch([])
        openFriends(app)
        XCTAssertTrue(app.staticTexts["Friends need an account"].waitForExistence(timeout: 5))
    }

    @MainActor func testNewAccountsPickAUsernameInTheTour() {
        let app = XCUIApplication()
        app.launchArguments = ["-skipAuth", "-resetData", "-resetTutorial", "-showTutorial", "-fakeFriends"]
        app.launch()
        let skip = app.buttons["tutorial-skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 10))
        let hittable = expectation(for: NSPredicate(format: "hittable == true"), evaluatedWith: skip)
        wait(for: [hittable], timeout: 5)
        skip.tap()

        XCTAssertTrue(app.staticTexts["tutorial-username-title"].waitForExistence(timeout: 5), "pick a username first")
        let field = app.textFields["username-field"]
        field.tap()
        field.typeText("eldad.t")
        app.buttons["tutorial-username-continue"].tap()
        XCTAssertTrue(app.staticTexts["tutorial-preferences-title"].waitForExistence(timeout: 5), "then what do you like")
    }
}

extension XCUIElement {
    /// Selects everything in a text field and types over it.
    func clearAndType(_ text: String) {
        tap()
        if let current = value as? String, !current.isEmpty, current != placeholderValue {
            typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
        }
        typeText(text)
    }
}
