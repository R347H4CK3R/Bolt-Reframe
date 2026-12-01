import XCTest

@MainActor
final class BoltPeerStatusUITests: XCTestCase {
    func testReadyAndBothBlockedStates() {
        let scenarios = [
            ("activity_unavailable", "Windows could not check activity", false),
            ("game_active", "A game or launcher is active", false),
            ("ready", "Choose an action", true)
        ]
        for (wire, message, enabled) in scenarios {
            let app = XCUIApplication()
            app.launchArguments = ["--bolt-peer-status-fixture", wire, "-bolt.connection.mode", "auto"]
            app.launchArguments.append("--bolt-ephemeral-chat")
        app.launch()
            let tab = app.tabBars.buttons["Toolbox"]
            XCTAssertTrue(tab.waitForExistence(timeout: 15))
            tab.tap()
            let link = app.buttons["Windows PC"]
            XCTAssertTrue(link.waitForExistence(timeout: 10))
            link.tap()
            let check = app.buttons["Check connection"]
            XCTAssertTrue(check.waitForExistence(timeout: 15))
            check.tap()
            let status = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", message)).firstMatch
            XCTAssertTrue(status.waitForExistence(timeout: 12))
            let launch = app.buttons["Open Calculator on Windows"]
            XCTAssertTrue(launch.exists)
            XCTAssertEqual(launch.isEnabled, enabled)
            if wire == "ready" {
                let custom = app.buttons["Open Sample PC App on Windows"]
                for _ in 0..<3 where !custom.isHittable { app.swipeUp() }
                XCTAssertTrue(custom.isHittable && custom.isEnabled)
                custom.tap()
                let approve = app.buttons["Open Sample PC App"]
                XCTAssertTrue(approve.waitForExistence(timeout: 8),
                              "A PC-approved shortcut still requires phone confirmation")
                let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                a.name = "Bolt-2-Custom-PC-Action-Confirmation-Simulator-Fixture"
                a.lifetime = .keepAlways
                add(a)
                app.buttons["Cancel"].tap()
                XCTAssertTrue(launch.exists)
            }
            if wire == "activity_unavailable" {
                let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                a.name = "Bolt-Read-Only-Windows-Status-Simulator-Fixture"
                a.lifetime = .keepAlways
                add(a)
            }
            app.terminate()
        }
    }
}
