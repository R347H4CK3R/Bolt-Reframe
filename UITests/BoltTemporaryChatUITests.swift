import XCTest

@MainActor
final class BoltTemporaryChatUITests: XCTestCase {
    func testTemporaryChatIsSeparateDoesNotEnterHistoryAndStartsEmptyAgain() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-bolt.connection.mode", "offline"]
        app.launchEnvironment["BOLT_CHAT_TEST_NAMESPACE"] = UUID().uuidString
        app.launch()

        let ordinary = app.descendants(matching: .any)["bolt-question"].firstMatch
        XCTAssertTrue(ordinary.waitForExistence(timeout: 20))
        ordinary.tap()
        ordinary.typeText("Calculate: 354 + 1")
        app.buttons["Send message"].tap()
        XCTAssertTrue(app.staticTexts["355"].waitForExistence(timeout: 15))

        let start = app.buttons["bolt-temporary-chat"]
        XCTAssertTrue(start.waitForExistence(timeout: 12))
        start.tap()
        XCTAssertTrue(app.navigationBars["Temporary Chat"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["bolt-temporary-explanation"].exists)
        XCTAssertFalse(app.buttons["bolt-save-voice-correction"].isHittable)
        let message = app.descendants(matching: .any)["bolt-temporary-input"].firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: 10))
        message.tap()
        message.typeText("Calculate: 876 + 1")
        app.buttons["bolt-temporary-send"].tap()
        XCTAssertTrue(app.staticTexts["877"].waitForExistence(timeout: 12))

        app.buttons["bolt-temporary-done"].tap()
        XCTAssertTrue(app.staticTexts["355"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["877"].isHittable)
        start.tap()
        XCTAssertTrue(message.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["877"].isHittable)
        app.buttons["bolt-temporary-done"].tap()
        app.terminate()
        app.launch()

        XCTAssertTrue(app.staticTexts["355"].waitForExistence(timeout: 20))
        app.buttons["bolt-chat-history"].tap()
        let saved = app.buttons.containing(.staticText, identifier: "Calculate: 354 + 1").firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons.containing(.staticText, identifier: "Calculate: 876 + 1").firstMatch.exists)
    }
}
