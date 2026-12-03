import XCTest

@MainActor
final class BoltProjectsPersistenceUITests: XCTestCase {
    func testWorkKeepsIndependentProjectDraftNotesAndChecklistAcrossRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-bolt.connection.mode", "offline"]
        app.launchEnvironment["BOLT_CHAT_TEST_NAMESPACE"] = UUID().uuidString
        app.launch()

        let newProject = app.buttons["bolt-project-new"]
        let alpha = "QA Alpha Project", beta = "QA Beta Project"
        let brief = app.descendants(matching: .any)["bolt-project-brief"].firstMatch
        let notes = app.descendants(matching: .any)["bolt-project-notes"].firstMatch
        let composer = app.descendants(matching: .any)["bolt-question"].firstMatch

        func openLibrary() {
            let link = app.buttons["bolt-work-projects"]
            XCTAssertTrue(link.waitForExistence(timeout: 20))
            link.tap()
            XCTAssertTrue(newProject.waitForExistence(timeout: 10), "Work must open the persisted Projects library")
        }

        func project(_ title: String) -> XCUIElement {
            app.buttons.matching(identifier: "bolt-project-row")
                .matching(NSPredicate(format: "label == %@", title)).firstMatch
        }

        func create(_ title: String) {
            newProject.tap()
            let alert = app.alerts["New project"]
            let field = alert.textFields.firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 10))
            field.tap()
            field.typeText(title)
            alert.buttons["Create"].tap()
            XCTAssertTrue(project(title).waitForExistence(timeout: 10), "New item must be in the real local list")
        }

        func open(_ title: String) {
            let row = project(title)
            XCTAssertTrue(row.waitForExistence(timeout: 10))
            row.tap()
            XCTAssertTrue(brief.waitForExistence(timeout: 10))
        }

        openLibrary()
        create(alpha)
        create(beta)
        open(alpha)
        brief.tap()
        brief.typeText("Alpha saved work draft")
        let task = app.textFields["bolt-project-new-task"]
        XCTAssertTrue(task.waitForExistence(timeout: 10))
        task.tap()
        task.typeText("Alpha verify the release")
        app.buttons["Add task"].tap()
        let check = app.buttons["Alpha verify the release"]
        XCTAssertTrue(check.waitForExistence(timeout: 10))
        check.tap()
        XCTAssertEqual(check.value as? String, "Done")
        if !notes.isHittable { app.swipeUp() }
        XCTAssertTrue(notes.waitForExistence(timeout: 10))
        notes.tap()
        notes.typeText("Alpha saved private note")
        app.buttons["bolt-project-save"].tap()

        app.terminate()
        app.launch()
        openLibrary()
        open(beta)
        XCTAssertNotEqual(brief.value as? String, "Alpha saved work draft", "Beta must not inherit Alpha’s draft")
        XCTAssertFalse(app.buttons["Alpha verify the release"].exists, "Beta must not inherit Alpha’s checklist")
        app.navigationBars["Project"].buttons["Project brief"].tap()
        open(alpha)
        XCTAssertEqual(brief.value as? String, "Alpha saved work draft")
        XCTAssertEqual(check.value as? String, "Done")
        if !notes.isHittable { app.swipeUp() }
        XCTAssertEqual(notes.value as? String, "Alpha saved private note")
        app.navigationBars["Project"].buttons["Project brief"].tap()
        app.navigationBars["Project brief"].buttons["Bolt"].tap()
        XCTAssertTrue(composer.waitForExistence(timeout: 10))
        XCTAssertNotEqual(composer.value as? String, "Alpha saved work draft", "A saved project must not populate ordinary chat")
    }
}
