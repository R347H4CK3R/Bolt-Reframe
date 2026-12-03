import XCTest

@MainActor
final class BoltV4WelcomeUITests: XCTestCase {
    func testResearchDraftUsesRealComposerWithoutSendingAndTemporaryChatRemainsSeparate() throws {
        #if targetEnvironment(simulator)
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--bolt-ephemeral-chat", "-bolt.connection.mode", "offline"]
        defer { app.terminate() }
        app.launch()
        XCTAssertTrue(app.staticTexts["Intelligence without limits."].waitForExistence(timeout: 12))
        XCTAssertFalse(app.staticTexts["Local intelligence"].exists, "Idle must not be labeled as local inference")
        let research = app.buttons["bolt-v4-suggestion-research"]
        for _ in 0..<4 where !research.isHittable { app.swipeUp() }
        XCTAssertTrue(research.isHittable)
        research.tap()
        let composer = app.descendants(matching: .any)["bolt-question"].firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 8))
        let draft = "Help me plan research. Ask what I want to find, and distinguish verified sources from suggestions."
        XCTAssertEqual(composer.value as? String, draft)
        XCTAssertFalse(app.staticTexts[draft].exists, "Selecting a suggestion must not send it")

        let temporary = app.buttons["bolt-temporary-chat"]
        XCTAssertTrue(temporary.isHittable)
        temporary.tap()
        XCTAssertTrue(app.navigationBars["Temporary Chat"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts[draft].exists, "Ordinary draft must not leak to Temporary Chat")
        #else
        throw XCTSkip("Run on a disposable iPhone Simulator.")
        #endif
    }
}
