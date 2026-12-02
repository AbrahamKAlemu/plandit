import XCTest

/// D-1, the first-run tutorial. `-showTutorial` counts the `-skipAuth` account as brand-new, so the
/// real decision runs, including the record that it was finished; `-resetTutorial` forgets that record.
///
/// Screenshot passes set `TEST_RUNNER_TUTORIAL_APPEARANCE` (light or dark) and
/// `TEST_RUNNER_TUTORIAL_TEXT_SIZE` (a UIContentSizeCategory name) on `xcodebuild`; the default is
/// light at the simulator's text size.
final class TutorialFlowTests: XCTestCase {
    private let pages = [
        ("Share the saved places you want to visit", "Add a place from Instagram or TikTok."),
        ("Tell us what you want your day to look like", "Pick your saved places, then set your time and budget."),
        ("Get a plan for your day", "See your stops in order and how to get between them."),
    ]

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    @MainActor private func launch(_ arguments: [String], textSize: String? = nil) -> XCUIApplication {
        let environment = ProcessInfo.processInfo.environment
        var display = ["-plandit.appearanceMode", environment["TUTORIAL_APPEARANCE"] ?? "light"]
        if let size = textSize ?? environment["TUTORIAL_TEXT_SIZE"] {
            display += ["-UIPreferredContentSizeCategoryName", size]
        }
        let app = XCUIApplication()
        app.launchArguments = ["-skipAuth"] + arguments + display
        app.launch()
        return app
    }

    @MainActor private func waitUntilHittable(_ element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        let hittable = expectation(for: NSPredicate(format: "exists == true AND hittable == true"), evaluatedWith: element)
        return XCTWaiter().wait(for: [hittable], timeout: timeout) == .completed
    }

    /// Waits for a page turn to settle: page `number`'s title on screen, the previous one slid away,
    /// then past Continue's 300 ms double-tap window, so the next deliberate tap isn't swallowed.
    @MainActor private func waitForPage(_ number: Int, in app: XCUIApplication) {
        XCTAssertTrue(waitUntilHittable(app.staticTexts["tutorial-title-\(number)"], timeout: 10), "page \(number) is on screen")
        if number > 1 {
            let previous = app.staticTexts["tutorial-title-\(number - 1)"]
            let gone = expectation(for: NSPredicate(format: "exists == false OR hittable == false"), evaluatedWith: previous)
            XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 5), .completed, "page \(number - 1) has slid away")
        }
        Thread.sleep(forTimeInterval: 0.35)
    }

    /// The step before the last: "What do you like?", with the picker.
    @MainActor private func waitForPreferences(_ app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts["tutorial-preferences-title"].waitForExistence(timeout: 5), "what do you like?")
        XCTAssertTrue(app.buttons["prefer-food"].exists)
        XCTAssertTrue(app.buttons["drink-matcha"].exists)
    }

    /// Passes "What do you like?" with Skip this, then waits for the last step.
    @MainActor private func waitForTryIt(_ app: XCUIApplication) {
        waitForPreferences(app)
        app.buttons["tutorial-preferences-skip"].tap()
        waitForSaveStep(app)
    }

    /// The last step is on screen: "Save your first place", with a link field.
    @MainActor private func waitForSaveStep(_ app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts["tutorial-try-title"].waitForExistence(timeout: 5), "the last step: save a place")
        XCTAssertEqual(app.staticTexts["tutorial-try-title"].label, "Save your first place")
        XCTAssertTrue(app.textFields["tutorial-link"].exists)
        XCTAssertFalse(app.buttons["plan-button"].exists, "not on the map yet")
    }

    /// The real action: paste a link, Plandit finds the place (`-fakeExtraction match` finds Levain
    /// Bakery), add it to today. This is what finishes the tutorial.
    @MainActor private func saveAPlaceAndAddItToToday(_ app: XCUIApplication) {
        let field = app.textFields["tutorial-link"]
        field.tap()
        field.typeText("https://www.tiktok.com/@uws.snacks/video/7400000000000000099")
        app.buttons["tutorial-save"].tap()
        let title = app.staticTexts["tutorial-try-title"]
        let foundTitle = expectation(for: NSPredicate(format: "label BEGINSWITH 'Found'"), evaluatedWith: title)
        let waited = XCTWaiter().wait(for: [foundTitle], timeout: 10)
        XCTAssertEqual(waited, .completed, "Plandit found the place: \(title.label)")
        XCTAssertEqual(title.label, "Found Levain Bakery")
        app.buttons["tutorial-add-to-today"].tap()
        XCTAssertTrue(app.buttons["plan-button"].waitForExistence(timeout: 5), "then the map")
    }

    @MainActor func testSkipGoesToTheLastStepAndNotNowEndsTheTour() {
        let app = launch(["-resetTutorial", "-showTutorial"])
        let skip = app.buttons["tutorial-skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 10))
        XCTAssertTrue(waitUntilHittable(app.staticTexts["tutorial-title-1"]))
        XCTAssertFalse(app.buttons["plan-button"].exists, "the tutorial comes before the map")

        skip.tap()
        waitForTryIt(app)
        XCTAssertFalse(app.buttons["tutorial-skip"].exists, "the last step has no Skip")
        app.buttons["tutorial-later"].tap()
        XCTAssertTrue(app.buttons["plan-button"].waitForExistence(timeout: 5), "Not now opens the map")

        // Not now ends the tour, even with nothing saved: it doesn't come back.
        app.terminate()
        let relaunched = launch(["-showTutorial"])
        XCTAssertTrue(relaunched.buttons["plan-button"].waitForExistence(timeout: 10))
        XCTAssertFalse(relaunched.buttons["tutorial-skip"].exists, "a relaunch doesn't repeat the tour")
    }

    @MainActor func testSavingAPlaceFinishesTheTourForGood() {
        let app = launch(["-resetTutorial", "-showTutorial", "-resetData", "-fakeExtraction", "match"])
        let skip = app.buttons["tutorial-skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 10))
        XCTAssertTrue(waitUntilHittable(skip))
        skip.tap()
        waitForTryIt(app)
        saveAPlaceAndAddItToToday(app)
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS 'Levain Bakery'")).firstMatch.waitForExistence(timeout: 5),
                      "Levain is in today's plan")

        app.terminate()
        let relaunched = launch(["-showTutorial"])
        XCTAssertTrue(relaunched.buttons["plan-button"].waitForExistence(timeout: 10))
        XCTAssertFalse(relaunched.buttons["tutorial-skip"].exists, "a relaunch never repeats the tutorial")
    }

    @MainActor func testPickingFavoritesSavesThemToTheProfile() {
        let app = launch(["-resetTutorial", "-showTutorial", "-resetData", "-startDetent", "large"])
        let skip = app.buttons["tutorial-skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 10))
        XCTAssertTrue(waitUntilHittable(skip))
        skip.tap()
        waitForPreferences(app)

        app.buttons["prefer-food"].tap()
        app.buttons["drink-matcha"].tap()
        XCTAssertTrue(app.buttons["prefer-food"].isSelected)
        XCTAssertTrue(app.buttons["drink-matcha"].isSelected)
        // Budget comes first on the step, so the slider is on screen without scrolling.
        let slider = app.sliders["prefer-budget"]
        XCTAssertTrue(waitUntilHittable(slider))
        slider.adjust(toNormalizedSliderPosition: 0.1)
        XCTAssertFalse((slider.value as? String ?? "").contains("$60"), "the slider moved: \(slider.value ?? "")")
        app.buttons["tutorial-preferences-continue"].tap()
        waitForSaveStep(app)
        app.buttons["tutorial-later"].tap()

        XCTAssertTrue(app.buttons["plan-button"].waitForExistence(timeout: 5))
        app.buttons["Profile"].firstMatch.tap()
        let favorites = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Favorites'")).firstMatch
        XCTAssertTrue(favorites.waitForExistence(timeout: 5))
        UITestScrolling.scrollIntoView(favorites, in: app)
        XCTAssertTrue(favorites.label.contains("Food and Matcha"), favorites.label)
        let budget = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Default budget'")).firstMatch
        XCTAssertFalse(budget.label.contains("$60"), "the slider changed the budget: \(budget.label)")

        // Favorites can be changed later in Profile.
        favorites.tap()
        XCTAssertTrue(app.navigationBars["Favorites"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["prefer-food"].isSelected)
        XCTAssertFalse(app.sliders["prefer-budget"].exists, "budget has its own row in Profile")
    }

    @MainActor func testSkipOnTheLastPageGoesToTheLastStep() {
        let app = launch(["-resetTutorial", "-showTutorial"])
        let continueButton = app.buttons["tutorial-continue"]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 10))
        for earlier in 1..<3 {
            waitForPage(earlier, in: app)
            continueButton.tap()
        }
        waitForPage(3, in: app)
        app.buttons["tutorial-skip"].tap()
        waitForTryIt(app)
    }

    @MainActor func testALinkThatIsntAPlacePostSaysSo() {
        let app = launch(["-resetTutorial", "-showTutorial"])
        let skip = app.buttons["tutorial-skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 10))
        XCTAssertTrue(waitUntilHittable(skip))
        skip.tap()
        waitForTryIt(app)
        let field = app.textFields["tutorial-link"]
        field.tap()
        field.typeText("not a link")
        app.buttons["tutorial-save"].tap()
        XCTAssertTrue(app.staticTexts["tutorial-link-error"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.textFields["tutorial-link"].exists, "still on the last step")
    }

    /// Signing out keeps the record, so "never shown again" doesn't hang on anything else. Only
    /// deleting the account forgets it.
    @MainActor func testSigningOutKeepsTheFinishedRecord() {
        let app = launch(["-resetTutorial", "-showTutorial", "-resetData", "-fakeExtraction", "match", "-startDetent", "large"])
        let skip = app.buttons["tutorial-skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 10))
        XCTAssertTrue(waitUntilHittable(skip))
        skip.tap()
        waitForTryIt(app)
        saveAPlaceAndAddItToToday(app)
        app.buttons["Profile"].firstMatch.tap()

        // Profile → Account → Sign out, below the stats and recent plans.
        let signOut = app.buttons["sign-out"]
        XCTAssertTrue(signOut.waitForExistence(timeout: 10))
        UITestScrolling.scrollIntoView(signOut, in: app)
        XCTAssertTrue(waitUntilHittable(signOut, timeout: 10))
        signOut.tap()
        XCTAssertTrue(app.descendants(matching: .any)["welcome-screen"].waitForExistence(timeout: 10), "signed out")

        // -skipAuth signs the same local account back in.
        app.terminate()
        let relaunched = launch(["-showTutorial"])
        XCTAssertTrue(relaunched.buttons["plan-button"].waitForExistence(timeout: 10))
        XCTAssertFalse(relaunched.buttons["tutorial-skip"].exists, "signing out didn't erase the finished record")
    }

    @MainActor func testContinueWalksThroughThreePagesThenTheLastStep() {
        let app = launch(["-resetTutorial", "-showTutorial"])
        let continueButton = app.buttons["tutorial-continue"]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 10))
        XCTAssertEqual(continueButton.label, "Continue")

        for (index, page) in pages.enumerated() {
            let number = index + 1
            let title = app.staticTexts["tutorial-title-\(number)"]
            waitForPage(number, in: app)
            XCTAssertEqual(title.label, page.0)
            XCTAssertEqual(title.value as? String, "Page \(number) of 3", "VoiceOver hears the page number")
            XCTAssertEqual(app.staticTexts["tutorial-subtitle-\(number)"].label, page.1)
            XCTAssertTrue(continueButton.isHittable, "Continue stays reachable")

            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "tutorial-page-\(number)"
            shot.lifetime = .keepAlways
            add(shot)

            continueButton.tap()
        }
        waitForTryIt(app)
        XCTAssertFalse(continueButton.exists)
    }

    /// A second tap while the page is still turning must not skip the next page unread.
    @MainActor func testADoubleTapOnContinueTurnsOnePage() {
        let app = launch(["-resetTutorial", "-showTutorial"])
        let continueButton = app.buttons["tutorial-continue"]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 10))
        waitForPage(1, in: app)

        continueButton.doubleTap()
        waitForPage(2, in: app)
        XCTAssertFalse(app.staticTexts["tutorial-title-3"].isHittable, "page 2, not page 3")

        continueButton.doubleTap()
        waitForPage(3, in: app)
        XCTAssertFalse(app.buttons["plan-button"].exists, "page 3 is shown, not skipped")

        continueButton.tap()
        waitForTryIt(app)
    }

    /// At the largest accessibility text size the words come first: the drawing steps aside.
    @MainActor func testAtTheLargestTextSizeTheWordsSitAboveContinue() {
        let app = launch(["-resetTutorial", "-showTutorial"], textSize: "UICTContentSizeCategoryAccessibilityXXXL")
        let continueButton = app.buttons["tutorial-continue"]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 10))

        for number in 1...3 {
            let title = app.staticTexts["tutorial-title-\(number)"]
            waitForPage(number, in: app)
            XCTAssertLessThanOrEqual(title.frame.maxY, continueButton.frame.minY, "page \(number): the whole title is above Continue")
            XCTAssertLessThan(app.staticTexts["tutorial-subtitle-\(number)"].frame.minY, continueButton.frame.minY, "page \(number): the subtitle starts above it")
            if number < 3 { continueButton.tap() }
        }
    }

    @MainActor func testSwipeMovesForward() {
        let app = launch(["-resetTutorial", "-showTutorial"])
        let first = app.staticTexts["tutorial-title-1"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertTrue(waitUntilHittable(first))

        first.swipeLeft()
        XCTAssertTrue(waitUntilHittable(app.staticTexts["tutorial-title-2"]))
        XCTAssertFalse(first.isHittable)
    }

    @MainActor func testTargetsAreAtLeast44Points() {
        let app = launch(["-resetTutorial", "-showTutorial"])
        let skip = app.buttons["tutorial-skip"]
        let continueButton = app.buttons["tutorial-continue"]
        XCTAssertTrue(skip.waitForExistence(timeout: 10))
        XCTAssertEqual(skip.label, "Skip")

        for button in [skip, continueButton] {
            XCTAssertGreaterThanOrEqual(button.frame.width, 44, button.identifier)
            XCTAssertGreaterThanOrEqual(button.frame.height, 44, button.identifier)
        }
        XCTAssertLessThan(skip.frame.midY, continueButton.frame.minY, "Skip at the top, Continue at the bottom")
        XCTAssertGreaterThan(skip.frame.midX, app.frame.midX, "Skip on the right")
    }

    /// On iPad the card and buttons stay about 440 pt wide and centered, like Welcome (W-4).
    /// On iPhone this holds anyway.
    @MainActor func testTheColumnIsAtMost440PointsWideAndCentered() {
        let app = launch(["-resetTutorial", "-showTutorial"])
        let continueButton = app.buttons["tutorial-continue"]
        let title = app.staticTexts["tutorial-title-1"]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 10))
        XCTAssertTrue(waitUntilHittable(title))

        XCTAssertLessThanOrEqual(continueButton.frame.width, 440)
        XCTAssertEqual(continueButton.frame.midX, app.frame.midX, accuracy: 1, "centered")
        XCTAssertGreaterThanOrEqual(title.frame.minX, continueButton.frame.minX, "the card sits in the same column")
        XCTAssertLessThanOrEqual(title.frame.maxX, continueButton.frame.maxX)
        XCTAssertLessThanOrEqual(app.buttons["tutorial-skip"].frame.maxX, continueButton.frame.maxX + 1, "Skip sits over the column")
    }

    @MainActor func testEveryPagePassesTheAccessibilityAudit() throws {
        let app = launch(["-resetTutorial", "-showTutorial"])
        let continueButton = app.buttons["tutorial-continue"]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 10))

        for number in 1...3 {
            waitForPage(number, in: app)
            try app.performAccessibilityAudit { issue in
                // The logo stops growing past the largest standard size, on purpose (TutorialView).
                let isLogo = issue.auditType == .dynamicType && issue.element?.label == "Plandit"
                // The status bar belongs to the system.
                return isLogo || issue.element?.elementType == .statusBar
            }
            if number < 3 { continueButton.tap() }
        }
    }

    @MainActor func testSkipAuthAloneNeverShowsIt() {
        // Even with the record forgotten: the local test account is not a new account.
        let app = launch(["-resetTutorial"])
        XCTAssertTrue(app.buttons["plan-button"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["tutorial-skip"].exists)
    }
}
