import XCTest

@MainActor
final class BoltGuestScriptUITests: XCTestCase {
    func testGuestScriptExampleRunsWithoutNetworkOrModel() {
        let app = XCUIApplication()
        app.launchArguments.append("--bolt-ephemeral-chat")
        app.launch()
        let desk = app.tabBars.buttons["Desk"]
        XCTAssertTrue(desk.waitForExistence(timeout: 12))
        desk.tap()
        let run = app.buttons["bolt-run-script"]
        for _ in 0..<5 where !(run.exists && run.isHittable) { app.swipeUp() }
        XCTAssertTrue(run.isHittable)
        run.tap()
        let result = app.staticTexts["bolt-script-output"]
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        XCTAssertEqual(result.label, "96")
        let proof = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        proof.name = "Bolt-021-Guest-Script"
        proof.lifetime = .keepAlways
        add(proof)
    }
}
