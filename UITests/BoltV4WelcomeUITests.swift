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
        var trace: [String] = []
        for step in 0...4 {
            let card = research.exists ? research.frame : .null
            let viewport = app.frame.intersection(transcript.frame)
            let intersection = viewport.intersection(card)
            let hit = research.exists && research.isHittable
            trace.append("step=\(step) app=\(app.frame) transcript=\(transcript.frame) card=\(card) "
                         + "clip=\(intersection) hittable=\(hit)")
            if hit || step == 4 || viewport.isNull || viewport.height < 44 { break }
            // The observed failure left Research above the scroller after
            // repeated upward swipes. Center it with a measured scroll in
            // either direction; the real Button must still accept a tap.
            let offset = card.isNull ? -0.32 : (viewport.midY - card.midY) / viewport.height
            if !card.isNull && abs(offset) < 0.04 { break }
            let delta = min(0.58, max(-0.58, offset))
            trace.append("scrollDelta=\(delta) of viewport")
            let start = transcript.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5 - delta / 2))
            let end = transcript.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5 + delta / 2))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.20)
        }
        let placement = trace.joined(separator: " | ")
        XCTAssertTrue(research.exists, "Research must be exposed as a real accessibility Button. \(placement)")
        XCTAssertTrue(research.isHittable, "Research must be tappable after scrolling. \(placement)")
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
