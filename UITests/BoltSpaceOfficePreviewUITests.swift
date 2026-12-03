import XCTest

@MainActor
final class BoltSpaceOfficePreviewUITests: XCTestCase {
    func testReadOnlyOfficePreviewDisplaysNativeFixtureOffline() throws {
        // Requires the verified app-private synthetic DOCX staged before XCTest launch.
        guard ProcessInfo.processInfo.environment["BOLT_RUN_OFFICE_FIXTURE"] == "1" else {
            throw XCTSkip("Optional Office rendering fixture not staged in this run; see the Space fixture recipe.")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-bolt.connection.mode", "offline"]
        app.launch()
        app.tabBars.buttons["More"].tap()
        let entry = app.buttons["bolt-v3-space"]
        XCTAssertTrue(entry.waitForExistence(timeout: 15))
        entry.tap()
        XCTAssertTrue(app.buttons["bolt-space-layout"].waitForExistence(timeout: 10))
        let doc = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "bolt-space-item-Documents:"))
            .matching(NSPredicate(format: "label CONTAINS %@", "BoltOfficeFixture.docx")).firstMatch
        XCTAssertTrue(doc.waitForExistence(timeout: 12), "The staged real DOCX must be indexed in Space")
        doc.tap()
        XCTAssertTrue(app.staticTexts["bolt-space-office-ready"].waitForExistence(timeout: 15))
        let rendered = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Bolt offline Office fixture content")).firstMatch
        XCTAssertTrue(rendered.waitForExistence(timeout: 20),
                      "Quick Look did not expose the actual DOCX content; ready text alone is not evidence of rendering.")
        XCTAssertFalse(app.buttons["Edit"].isHittable)
    }
}
