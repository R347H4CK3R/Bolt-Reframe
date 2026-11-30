import XCTest

@MainActor
final class BoltDeskUITests: XCTestCase {
    func testDeskHomeRunsNoteURLsInItsTerminal() {
        let app = XCUIApplication()
        app.launch()
        let tab = app.tabBars.buttons["Desk"]
        XCTAssertTrue(tab.waitForExistence(timeout: 15))
        tab.tap()
        XCTAssertTrue(app.navigationBars["Virtual Desk"].waitForExistence(timeout: 10))
        let note = app.textViews["Note contents"]
        XCTAssertTrue(note.waitForExistence(timeout: 10))
        note.tap()
        note.typeText("https://example.com/manual")
        let command = app.textFields["bolt-terminal-input"]
        for _ in 0..<3 where !command.isHittable { app.swipeUp() }
        XCTAssertTrue(command.isHittable)
        command.tap()
        command.typeText("urls\n")
        let result = app.staticTexts["bolt-terminal-output"]
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        XCTAssertTrue(result.label.contains("1. https://example.com/manual"))
        if !result.isHittable { app.swipeUp() }
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "Bolt-020-Desk-Note-Terminal"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
