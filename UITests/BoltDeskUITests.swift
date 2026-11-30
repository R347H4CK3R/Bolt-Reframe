import XCTest

@MainActor
final class BoltDeskUITests: XCTestCase {
    func testDeskHomeRunsNoteURLsInItsTerminal() {
        let app = XCUIApplication()
        app.launchArguments.append("--bolt-desk-paste-fixture")
        app.launchArguments.append("--bolt-ephemeral-chat")
        app.launch()
        let tab = app.tabBars.buttons["Desk"]
        XCTAssertTrue(tab.waitForExistence(timeout: 15))
        tab.tap()
        XCTAssertTrue(app.navigationBars["Virtual Desk"].waitForExistence(timeout: 10))
        let note = app.textViews["Note contents"]
        XCTAssertTrue(note.waitForExistence(timeout: 10))
        let paste = app.buttons["bolt-note-paste"]
        XCTAssertTrue(paste.waitForExistence(timeout: 10))
        XCTAssertTrue(paste.isHittable)
        paste.tap()
        XCTAssertTrue(app.staticTexts["Pasted into this note. No link was opened."].waitForExistence(timeout: 8), "Clipboard action must acknowledge a successful insert")
        let matchesNote = NSPredicate(format: "value == %@", "https://example.com/manual")
        let exact = XCTNSPredicateExpectation(predicate: matchesNote, object: note)
        XCTAssertEqual(XCTWaiter.wait(for: [exact], timeout: 12), .completed, "Paste must preserve the full URL")
        let command = app.textFields["bolt-terminal-input"]
        for _ in 0..<3 where !command.isHittable { app.swipeUp() }
        XCTAssertTrue(command.isHittable)
        command.tap()
        command.typeText("urls\n")
        let result = app.staticTexts["bolt-terminal-output"]
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        XCTAssertEqual(result.label, "1. https://example.com/manual")
        if !result.isHittable { app.swipeUp() }
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "Bolt-020-Desk-Note-Terminal"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
