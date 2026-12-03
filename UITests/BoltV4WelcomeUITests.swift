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
        let transcript = app.scrollViews["bolt-chat-transcript"]
        XCTAssertTrue(transcript.waitForExistence(timeout: 5), "Welcome transcript scroll view missing")
        let research = app.buttons["bolt-v4-suggestion-research"]
        for _ in 0..<4 {
            if research.exists && research.isHittable { break }
            transcript.swipeUp()
        }
        if !research.exists || !research.isHittable {
            let frames = "app=\(app.frame), transcript=\(transcript.frame), research=\(research.frame)"
            print("Welcome hit-test failed: \(frames)")
            let hierarchy = XCTAttachment(string: frames + "\n" + transcript.debugDescription)
            hierarchy.name = "Welcome transcript accessibility hierarchy"
            hierarchy.lifetime = .keepAlways
            add(hierarchy)
        }
        XCTAssertTrue(research.exists, "Research must be exposed as a real accessibility Button")
        XCTAssertTrue(research.isHittable, "Research must be tappable after scrolling the transcript")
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
        let temporaryInput = app.descendants(matching: .any)["bolt-temporary-input"].firstMatch
        XCTAssertTrue(temporaryInput.waitForExistence(timeout: 5))
        XCTAssertNotEqual(temporaryInput.value as? String, draft, "Ordinary draft must not become the temporary input")
        XCTAssertFalse(app.staticTexts[draft].exists, "Ordinary draft must not leak to Temporary Chat")
        #else
        throw XCTSkip("Run on a disposable iPhone Simulator.")
        #endif
    }
}
