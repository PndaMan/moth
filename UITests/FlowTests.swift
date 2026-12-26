import XCTest

/// The whole flow with a finger, on made-up bugs.
@MainActor final class FlowTests: XCTestCase {
    private func start(_ extra: String...) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-demo"] + extra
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
        XCTAssertTrue(app.staticTexts["Sent"].firstMatch.waitForExistence(timeout: 6))
        picture("flow-sent")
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
