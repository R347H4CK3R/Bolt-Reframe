import XCTest

@MainActor
final class BoltSuggestionsUITests: XCTestCase {
    func testPrivateSuggestionDraftPersistsAndCanBeDeleted() {
        let app = XCUIApplication()
        let draft = "Show clearer offline help."
        app.launchArguments.append("--bolt-ephemeral-chat")
        app.launch()
        openSuggestions(app)
        let editor = app.descendants(matching: .any)["bolt-suggestion-text"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        editor.tap()
        editor.typeText(draft)
        let save = app.buttons["Save private draft"]
        XCTAssertTrue(save.isEnabled)
        save.tap()
        let saved = app.staticTexts[draft]
        if !saved.isHittable { app.swipeUp() }
        XCTAssertTrue(saved.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Share this draft"].exists)

        app.terminate()
        app.launchArguments.append("--bolt-ephemeral-chat")
        app.launch()
        openSuggestions(app)
        if !saved.isHittable { app.swipeUp() }
        XCTAssertTrue(saved.waitForExistence(timeout: 10))
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "Bolt-Suggestions-Drafts-Simulator"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        let remove = app.buttons["bolt-remove-draft"]
        if !remove.isHittable { app.swipeUp() }
        XCTAssertTrue(remove.waitForExistence(timeout: 10))
        XCTAssertTrue(remove.isHittable)
        remove.tap()
        let alert = app.alerts["Delete this draft?"]
        let confirm = alert.buttons["Confirm deletion"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        XCTAssertTrue(confirm.isHittable)
        confirm.tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 10))
        XCTAssertTrue(saved.waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["No saved suggestions yet."].waitForExistence(timeout: 10))
        app.terminate()
        app.launchArguments.append("--bolt-ephemeral-chat")
        app.launch()
        openSuggestions(app)
        if !app.staticTexts["No saved suggestions yet."].isHittable { app.swipeUp() }
        XCTAssertTrue(app.staticTexts["No saved suggestions yet."].waitForExistence(timeout: 10))
        XCTAssertFalse(saved.exists)
    }

    private func openSuggestions(_ app: XCUIApplication) {
        let toolbox = app.tabBars.buttons["Toolbox"]
        XCTAssertTrue(toolbox.waitForExistence(timeout: 15))
        toolbox.tap()
        let entry = app.buttons["Suggestions"]
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        entry.tap()
        XCTAssertTrue(app.navigationBars["Suggestions"].waitForExistence(timeout: 10))
    }
}
