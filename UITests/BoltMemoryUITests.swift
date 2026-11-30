import XCTest

@MainActor
final class BoltMemoryUITests: XCTestCase {
    func testPrivateMemorySurvivesRelaunch() {
        let app = XCUIApplication()
        app.launchArguments.append("--bolt-ephemeral-chat")
        app.launch()
        let tab=app.tabBars.buttons["Memory"]
        XCTAssertTrue(tab.waitForExistence(timeout:15))
        tab.tap()
        let editor=app.descendants(matching:.any)["bolt-memory-editor"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout:10))
        editor.tap()
        let example="The wrench set lives in the top drawer."
        editor.typeText(example)
        let save=app.buttons["Save private note"]
        XCTAssertTrue(save.isEnabled)
        save.tap()
        XCTAssertTrue(app.staticTexts[example].waitForExistence(timeout:10))
        app.terminate()
        app.launchArguments.append("--bolt-ephemeral-chat")
        app.launch()
        let memoryTab=app.tabBars.buttons["Memory"]
        XCTAssertTrue(memoryTab.waitForExistence(timeout:10))
        memoryTab.tap()
        XCTAssertTrue(app.staticTexts[example].waitForExistence(timeout:10))
        let publicEditor=app.textFields["bolt-public-source-editor"]
        if !publicEditor.isHittable {app.swipeUp()}
        XCTAssertTrue(publicEditor.waitForExistence(timeout:10))
        if !app.staticTexts[example].isHittable {app.swipeDown()}
        let image=XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        image.name="Bolt-Memory-0.1.8-build10"
        image.lifetime = .keepAlways
        add(image)
        let remove=app.buttons["bolt-delete-note"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout:10))
        remove.tap()
        let confirm=app.alerts.buttons["Delete note"]
        XCTAssertTrue(confirm.waitForExistence(timeout:6))
        confirm.tap()
        XCTAssertTrue(app.staticTexts[example].waitForNonExistence(timeout:10))
        app.terminate()
        app.launchArguments.append("--bolt-ephemeral-chat")
        app.launch()
        let restoredMemoryTab=app.tabBars.buttons["Memory"]
        XCTAssertTrue(restoredMemoryTab.waitForExistence(timeout:10))
        restoredMemoryTab.tap()
        XCTAssertTrue(app.descendants(matching:.any)["bolt-memory-editor"].firstMatch.waitForExistence(timeout:10))
        XCTAssertFalse(app.staticTexts[example].exists)
    }
}
