import XCTest

@MainActor
final class BoltSeparateWorkModeUITests: XCTestCase {
    func testWorkDraftIsPrivateAcrossTabSwitchesTemporaryChatAndRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-bolt.connection.mode", "offline"]
        app.launchEnvironment["BOLT_CHAT_TEST_NAMESPACE"] = UUID().uuidString
        app.launch()

        let ordinary = app.descendants(matching: .any)["bolt-question"].firstMatch
        let workTitle = app.textFields["bolt-work-mode-title"]
        let temporary = app.descendants(matching: .any)["bolt-temporary-input"].firstMatch
        let workTab = app.tabBars.buttons["Work"]
        let chatToken = "Synthetic ordinary draft"
        let workToken = "Synthetic independent task"
        let temporaryToken = "Synthetic temporary message"

        XCTAssertTrue(ordinary.waitForExistence(timeout: 20))
        ordinary.tap()
        ordinary.typeText(chatToken)
        if !workTab.isHittable {
            app.scrollViews["bolt-chat-transcript"].firstMatch.swipeDown()
        }
        XCTAssertTrue(workTab.isHittable, "Work tab must be available without submitting the ordinary draft")
        workTab.tap()
        XCTAssertTrue(workTitle.waitForExistence(timeout: 15))
        XCTAssertNotEqual(workTitle.value as? String, chatToken)
        workTitle.tap()
        workTitle.typeText(workToken)
        XCTAssertEqual(workTitle.value as? String, workToken)
        app.buttons["bolt-work-open-chat"].tap()

        XCTAssertTrue(ordinary.waitForExistence(timeout: 10))
        XCTAssertEqual(ordinary.value as? String, chatToken, "Leaving Work must restore the ordinary draft, not replace it")
        app.buttons["bolt-temporary-chat"].tap()
        XCTAssertTrue(temporary.waitForExistence(timeout: 10))
        XCTAssertNotEqual(temporary.value as? String, workToken)
        XCTAssertNotEqual(temporary.value as? String, chatToken)
        temporary.tap()
        temporary.typeText(temporaryToken)
        app.buttons["bolt-temporary-done"].tap()
        XCTAssertEqual(ordinary.value as? String, chatToken)

        workTab.tap()
        XCTAssertTrue(workTitle.waitForExistence(timeout: 10))
        XCTAssertEqual(workTitle.value as? String, workToken, "An unsaved Work draft must survive a mode switch")
        app.buttons["bolt-work-mode-save"].tap()
        let projects = app.buttons["bolt-work-mode-projects"]
        if !projects.isHittable { app.swipeUp() }
        XCTAssertTrue(projects.waitForExistence(timeout: 10))
        projects.tap()
        XCTAssertTrue(app.buttons["bolt-project-new"].waitForExistence(timeout: 10), "Work Projects must open the saved Projects library")
        app.navigationBars["Projects"].buttons["Work"].tap()

        app.terminate()
        app.launch()
        XCTAssertTrue(ordinary.waitForExistence(timeout: 15))
        XCTAssertNotEqual(ordinary.value as? String, workToken, "The saved Work draft must not be injected into ordinary Chat on launch")
        workTab.tap()
        XCTAssertTrue(workTitle.waitForExistence(timeout: 10))
        XCTAssertEqual(workTitle.value as? String, workToken, "Explicitly saved Work draft must survive process termination")
    }
}
