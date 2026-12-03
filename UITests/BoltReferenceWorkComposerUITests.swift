import XCTest

@MainActor
final class BoltReferenceWorkComposerUITests: XCTestCase {
    func testWorkRoutesPreserveUnsentDraft() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-bolt.connection.mode", "offline"]
        app.launchEnvironment["BOLT_CHAT_TEST_NAMESPACE"] = UUID().uuidString
        app.launch()
        XCTAssertTrue(app.staticTexts["What should we work on?"].waitForExistence(timeout: 20))
        let composer = app.descendants(matching: .any)["bolt-question"].firstMatch
        XCTAssertTrue(composer.exists)
        let draft = "Calculate: 13 + 8"
        composer.tap()
        composer.typeText(draft)
        XCTAssertEqual(composer.value as? String, draft)

        func openWorkRoute(_ identifier: String) {
            let button = app.buttons[identifier].firstMatch
            if !button.isHittable && app.keyboards.firstMatch.exists {
                app.scrollViews["bolt-chat-transcript"].firstMatch.swipeDown()
            }
            XCTAssertTrue(button.isHittable, "\(identifier) should be reachable while a draft exists")
            button.tap()
        }

        openWorkRoute("bolt-work-projects")
        XCTAssertTrue(app.navigationBars["Project brief"].waitForExistence(timeout: 10))
        app.navigationBars["Project brief"].buttons["Bolt"].tap()
        XCTAssertEqual(composer.value as? String, draft, "Projects must not discard the draft")

        openWorkRoute("bolt-work-files")
        XCTAssertTrue(app.navigationBars["Virtual Desk"].waitForExistence(timeout: 10))
        app.buttons["Done"].tap()
        XCTAssertEqual(composer.value as? String, draft, "Files must not discard the draft")

        openWorkRoute("bolt-work-plugins")
        XCTAssertTrue(app.navigationBars["Skills & Plugins"].waitForExistence(timeout: 10))
        app.navigationBars["Skills & Plugins"].buttons["Bolt"].tap()
        XCTAssertEqual(composer.value as? String, draft, "Plugins must not discard the draft")

        XCTAssertFalse(app.staticTexts["21"].exists)
        app.buttons["Send message"].tap()
        XCTAssertTrue(app.staticTexts["21"].waitForExistence(timeout: 12))
    }
}
