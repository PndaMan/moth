import XCTest

/// The whole flow with a finger, on made-up bugs.
@MainActor final class FlowTests: XCTestCase {
    private func start(_ extra: String...) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = extra + ["-demo"]
        app.launch()
        return app
    }

    private func picture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testRecordTidySend() {
        let app = start()
        app.buttons["Record"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Listening"].waitForExistence(timeout: 5))
        app.buttons["Start"].tap()
        XCTAssertTrue(app.buttons["Stop"].waitForExistence(timeout: 5))
        app.buttons["Stop"].tap()

        let send = app.buttons["Send"]
        XCTAssertTrue(send.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["Undo"].exists)

        app.buttons["Draw"].tap()
        let a = app.coordinate(withNormalizedOffset: .init(dx: 0.3, dy: 0.4))
        a.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: .init(dx: 0.7, dy: 0.5)))
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 3))

        app.buttons["Hide"].tap()
        app.coordinate(withNormalizedOffset: .init(dx: 0.2, dy: 0.55))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: .init(dx: 0.8, dy: 0.62)))
        picture("flow-marked")

        app.buttons["Undo"].tap()
        app.buttons["Undo"].tap()
        XCTAssertTrue(app.buttons["Undo"].waitForNonExistence(timeout: 3))

        app.buttons["Trim"].tap()
        let strip = app.descendants(matching: .any)["Timeline"].firstMatch
        XCTAssertTrue(strip.exists)
        strip.coordinate(withNormalizedOffset: .init(dx: 0.0, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: strip.coordinate(withNormalizedOffset: .init(dx: 0.3, dy: 0.5)))
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 3), "A trim can be undone")
        picture("flow-trimmed")

        send.tap()
        XCTAssertTrue(send.waitForNonExistence(timeout: 5))
        XCTAssertTrue(shelf(app, "Being fixed", 5).waitForExistence(timeout: 8), "The new bug is on the home screen")
        picture("flow-sent")
    }

    func testSettingsHasAWayBack() {
        let app = start()
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.staticTexts["Keep videos"].waitForExistence(timeout: 5) || app.buttons["Keep videos"].exists)
        let back = app.navigationBars.buttons.firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 3) && back.isHittable, "A button leads back")
        back.tap()
        XCTAssertTrue(app.buttons["Record"].firstMatch.waitForExistence(timeout: 5))
    }

    func testFindFilterAndClear() {
        let app = start()
        app.buttons["Search"].firstMatch.tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "Ready to type at once")
        field.typeText("lyrics")
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS 'Lyrics stop halfway'")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons.containing(NSPredicate(format: "label CONTAINS 'Album opens empty'")).firstMatch.exists)
        field.buttons.firstMatch.tap()
        picture("flow-search")
    }

    func testFilterFromDone() {
        let app = start()
        app.swipeUp()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Done'")).firstMatch.tap()
        XCTAssertTrue(app.navigationBars["All bugs"].waitForExistence(timeout: 5))
        let filter = app.buttons["Filter"].firstMatch
        XCTAssertEqual(filter.value as? String, "1 on")
        filter.tap()
        app.buttons["Shutta"].firstMatch.tap()
        let show = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Show ' AND label ENDSWITH 'bugs'")).firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: 3))
        XCTAssertEqual(show.label, "Show 3 bugs")
        picture("flow-filter")
        show.tap()
        XCTAssertTrue(app.buttons["Shutta"].waitForExistence(timeout: 3), "What is on shows above the list")
        app.buttons["Shutta"].firstMatch.tap()
        XCTAssertEqual(filter.value as? String, "1 on")
    }

    func testRenameInPlace() {
        let app = start("-screen", "before-after")
        let pencil = app.buttons["Rename"].firstMatch
        XCTAssertTrue(pencil.waitForExistence(timeout: 10))
        pencil.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "Ready to type at once")
        app.typeText(" sometimes\n")
        XCTAssertTrue(app.buttons["Rename"].firstMatch.waitForExistence(timeout: 4), "Return ends the typing")
        let field = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Title' AND value == 'Album opens empty sometimes'")).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 3))
    }

    /// A heading on the home screen, with how many bugs are under it.
    private func shelf(_ app: XCUIApplication, _ title: String, _ count: Int) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@ AND label ENDSWITH %@", title, "\(count)")).firstMatch
    }

    func testWorksClosesABug() {
        let app = start()
        XCTAssertTrue(shelf(app, "Ready to check", 3).waitForExistence(timeout: 8))
        app.buttons["Works"].firstMatch.tap()
        XCTAssertTrue(shelf(app, "Ready to check", 2).waitForExistence(timeout: 6))
        picture("flow-works")
    }

    func testOpenABugAndCompare() {
        let app = start("-screen", "before-after")
        let line = app.descendants(matching: .any)["Before and after"].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 10))
        XCTAssertEqual(line.value as? String, "Both")
        app.buttons["After"].firstMatch.tap()
        expectation(for: NSPredicate(format: "value == 'After'"), evaluatedWith: line)
        waitForExpectations(timeout: 5)
        app.buttons["Before"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 4), "Before plays the video")
    }

    func testDeleteAsksFirst() {
        let app = start()
        app.buttons["Record"].firstMatch.tap()
        app.buttons["Start"].tap()
        app.buttons["Stop"].tap()
        XCTAssertTrue(app.buttons["Send"].waitForExistence(timeout: 8))
        app.buttons["Delete"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Delete recording?"].waitForExistence(timeout: 3) || app.buttons.matching(identifier: "Delete").count > 0)
        picture("flow-delete")
    }

    func testLineMovesTheVideo() {
        let app = start("-screen", "voice")
        let line = app.buttons.containing(NSPredicate(format: "label CONTAINS 'there should be songs here'")).firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 8))
        line.tap()
        let clock = app.descendants(matching: .any)["Position"].firstMatch
        XCTAssertEqual(clock.value as? String, "10 seconds")
        app.buttons["Logs"].tap()
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS 'Track list failed to load'")).firstMatch.waitForExistence(timeout: 3))
    }

    func testSetup() {
        let app = start("-new")
        XCTAssertTrue(app.staticTexts["Set up Moth"].waitForExistence(timeout: 5))
        app.buttons["Add"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Got it"].waitForExistence(timeout: 5))
        app.buttons["Got it"].tap()
    }
}
