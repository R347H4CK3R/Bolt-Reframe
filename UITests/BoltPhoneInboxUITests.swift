import XCTest

@MainActor
final class BoltPhoneInboxUITests: XCTestCase {
    func testPhoneInboxHonorsOfflineModeAndValidatesBeforeNetwork() {
        let app = XCUIApplication()
        app.launchArguments.append("--bolt-ephemeral-chat")
        app.launch()
        let toggle = app.buttons["bolt-connection-toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 20))
        if toggle.label == "Work offline" { toggle.tap() }
        XCTAssertEqual(toggle.label, "Go online")
        openInbox(in: app)
        let connect = app.buttons["Connect"]
        XCTAssertTrue(connect.waitForExistence(timeout: 12))
        XCTAssertFalse(connect.isEnabled)
        let status = app.staticTexts["boltSyncStatus"]
        XCTAssertEqual(status.label, "Offline. No inbox requests are sent.")
        XCTAssertTrue(app.secureTextFields["boltSyncToken"].exists)
        XCTAssertFalse(app.buttons["boltSyncSend"].exists)
        let capture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        capture.name = "Bolt-iPhone-Phone-Inbox-Offline"
        capture.lifetime = .keepAlways
        add(capture)

        app.tabBars.buttons["Assistant"].tap()
        XCTAssertTrue(toggle.waitForExistence(timeout: 12))
        if toggle.label == "Go online" { toggle.tap() }
        app.tabBars.buttons["Toolbox"].tap()
        if !connect.exists { openInbox(in: app) }
        XCTAssertTrue(connect.waitForExistence(timeout: 12))
        XCTAssertTrue(connect.isEnabled)
        connect.tap()
        let validation = NSPredicate(format: "label CONTAINS %@", "Enter a private HTTPS relay address")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: validation, object: status)], timeout: 12), .completed)
        XCTAssertFalse(app.buttons["boltSyncSend"].exists)
    }

    private func openInbox(in app: XCUIApplication) {
        app.tabBars.buttons["Toolbox"].tap()
        let link = app.buttons["bolt-open-phone-inbox"]
        XCTAssertTrue(link.waitForExistence(timeout: 12))
        link.tap()
    }
}
