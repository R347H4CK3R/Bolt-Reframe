import XCTest

@MainActor
final class BoltMemoryUITests: XCTestCase {
    func testPrivateMemorySurvivesRelaunch() {
        let app = XCUIApplication()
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
        app.launch()
        let memoryTab=app.tabBars.buttons["Memory"]
        XCTAssertTrue(memoryTab.waitForExistence(timeout:10))
        memoryTab.tap()
        XCTAssertTrue(app.staticTexts[example].waitForExistence(timeout:10))
        XCTAssertTrue(app.staticTexts["Daily public checks"].exists)
        let image=XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        image.name="Bolt-Memory-0.1.8"
        image.lifetime = .keepAlways
        add(image)
        let edit=app.buttons["Edit"]
        XCTAssertTrue(edit.exists)
        edit.tap()
        let remove=app.buttons.containing(NSPredicate(format:"label BEGINSWITH[c] %@", "Delete")).firstMatch
        if remove.waitForExistence(timeout:3) {
            remove.tap()
            let confirm=app.buttons["Delete"].firstMatch
            if confirm.exists {confirm.tap()}
        }
        XCTAssertTrue(app.staticTexts[example].waitForNonExistence(timeout:8))
    }
}
