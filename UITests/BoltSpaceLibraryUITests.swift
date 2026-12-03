import XCTest

@MainActor
final class BoltSpaceLibraryUITests: XCTestCase {
    func testSavedDeskNoteAppearsInSpaceFiltersAndOpensReadOnly() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-bolt.connection.mode", "offline"]
        app.launchEnvironment["BOLT_CHAT_TEST_NAMESPACE"] = UUID().uuidString
        let name = "QA Space " + String(UUID().uuidString.prefix(6))
        let payload = "Synthetic local note for Space QA"
        app.launch()

        let desk = app.buttons["bolt-open-desk"]
        XCTAssertTrue(desk.waitForExistence(timeout: 20))
        desk.tap()
        let noteName = app.textFields["Note name"]
        XCTAssertTrue(noteName.waitForExistence(timeout: 10))
        noteName.tap()
        noteName.typeText(name)
        let contents = app.textViews["Note contents"]
        XCTAssertTrue(contents.waitForExistence(timeout: 10))
        contents.tap()
        contents.typeText(payload)
        app.buttons["Save note"].tap()
        XCTAssertTrue(app.staticTexts["Note saved locally."].waitForExistence(timeout: 10))
        app.terminate()
        app.launch()

        app.tabBars.buttons["More"].tap()
        let space = app.buttons["bolt-v3-space"].firstMatch
        XCTAssertTrue(space.waitForExistence(timeout: 10))
        XCTAssertTrue(space.isHittable, "The Space tile must be tappable.")
        space.tap()
        let layout = app.buttons["bolt-space-layout"].firstMatch
        XCTAssertTrue(layout.waitForExistence(timeout: 10), "The Space tile did not open the library. UI: \(app.debugDescription)")
        let entry = app.descendants(matching: .any)["bolt-space-item-Notes:\(name)"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        app.buttons["Text files"].tap()
        XCTAssertFalse(entry.exists)
        app.buttons["Notes"].tap()
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        layout.tap()
        let grid = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "List view"), object: layout)
        XCTAssertEqual(XCTWaiter.wait(for: [grid], timeout: 5), .completed, "Must actually switch to grid")
        XCTAssertTrue(entry.waitForExistence(timeout: 10))
        entry.tap()
        XCTAssertTrue(app.staticTexts[payload].waitForExistence(timeout: 10))
        XCTAssertFalse(app.textViews.firstMatch.exists)
        app.navigationBars.firstMatch.buttons["BackButton"].tap()
        XCTAssertTrue(layout.waitForExistence(timeout: 10), "Back from the preview must return to Space")
        app.navigationBars.firstMatch.buttons["BackButton"].tap()
        XCTAssertTrue(space.waitForExistence(timeout: 10), "One Space tap must not push other catalog destinations")
    }
}
