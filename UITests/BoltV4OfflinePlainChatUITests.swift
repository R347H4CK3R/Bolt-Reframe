import XCTest

@MainActor
final class BoltV4OfflinePlainChatUITests: XCTestCase {
    func testAutoCannotOptInAndTemporaryDoesNotExposeOfflinePlainAction() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-bolt.connection.mode", "auto"]
        app.launchEnvironment["BOLT_CHAT_TEST_NAMESPACE"] = UUID().uuidString
        app.launch()

        let input = app.descendants(matching: .any)["bolt-question"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 20))
        input.tap()
        input.typeText("Calculate: 6 + 7")
        let menu = app.buttons["bolt-setup-menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 12))
        menu.tap()
        let action = app.buttons["bolt-offline-plain-choice"]
        XCTAssertTrue(action.waitForExistence(timeout: 10))
        XCTAssertFalse(action.isEnabled, "Auto must not authorize the offline-only route.")
        // Toggle the real connection mode from the same menu and use the
        // ordinary composer, which must still invoke the calculator tool.
        let menuToggle = app.buttons["bolt-setup-connection-toggle"]
        XCTAssertTrue(menuToggle.waitForExistence(timeout: 10))
        XCTAssertTrue(menuToggle.isHittable)
        menuToggle.tap()
        let switched = app.buttons["bolt-connection-toggle"]
        XCTAssertTrue(switched.waitForExistence(timeout: 10))
        XCTAssertEqual(switched.label, "Switch to Auto")
        app.buttons["Send message"].tap()
        XCTAssertTrue(app.staticTexts["13"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.descendants(matching: .any)["bolt-offline-plain-transient"].exists)

        app.buttons["bolt-temporary-chat"].tap()
        XCTAssertTrue(app.navigationBars["Temporary Chat"].waitForExistence(timeout: 12))
        XCTAssertFalse(action.isHittable)
        XCTAssertFalse(app.descendants(matching: .any)["bolt-offline-plain-transient"].isHittable)
    }
}
