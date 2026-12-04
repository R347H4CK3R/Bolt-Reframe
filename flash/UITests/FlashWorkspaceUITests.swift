import XCTest

@MainActor
final class FlashWorkspaceUITests: XCTestCase {
    func testTaskCompletesAndSurvivesRelaunch() throws {
        #if targetEnvironment(simulator)
        continueAfterFailure = false
        let app = XCUIApplication()
        let title = "FLASH synthetic task " + String(UUID().uuidString.prefix(8))
        app.launch()
        defer { app.terminate() }
        let field = app.textFields["flash-task-title"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["flash-runtime-status"].label.contains("not connected"))
        field.tap()
        field.typeText(title)
        app.buttons["flash-task-save"].tap()
        XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 8))
        let complete = app.buttons["Complete"].firstMatch  // Run on a fresh disposable Simulator.
        XCTAssertTrue(complete.isHittable)
        complete.tap()
        XCTAssertTrue(app.staticTexts["Completed"].waitForExistence(timeout: 8))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Completed"].exists)
        #else
        throw XCTSkip("Use a fresh disposable iPhone Simulator")
        #endif
    }
}
