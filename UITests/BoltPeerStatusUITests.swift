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
