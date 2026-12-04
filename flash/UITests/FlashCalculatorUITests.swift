import XCTest

@MainActor
final class FlashCalculatorUITests: XCTestCase {
    func testApprovedCalculationPersistsAndCancelWithoutApprovalDoesNotRun() throws {
        #if targetEnvironment(simulator)
        continueAfterFailure = false
        let app = XCUIApplication()
        defer { app.terminate() }
        app.launch()
        let link = app.buttons["flash-open-calculator"].firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 10))
        link.tap()
        let left = app.textFields["flash-calculator-left"]
        let right = app.textFields["flash-calculator-right"]
        let review = app.buttons["flash-calculator-review"]
        XCTAssertTrue(left.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["flash-calculator-empty"].waitForExistence(timeout: 8))
        left.tap()
        left.typeText("19")
        right.tap()
        right.typeText("23")
        review.tap()
        let prompt = app.alerts["Approve this calculation?"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 8))
        XCTAssertTrue(prompt.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "19 + 23")).firstMatch.exists)
        prompt.buttons["Cancel"].tap()
        XCTAssertTrue(app.staticTexts["flash-calculator-empty"].exists)
        XCTAssertFalse(app.staticTexts["Result: 42"].exists)

        review.tap()
        XCTAssertTrue(prompt.waitForExistence(timeout: 8))
        prompt.buttons["Run calculation"].tap()
        XCTAssertTrue(app.staticTexts["Result: 42"].waitForExistence(timeout: 8))

        app.terminate()
        app.launch()
        XCTAssertTrue(link.waitForExistence(timeout: 8))
        link.tap()
        XCTAssertTrue(app.staticTexts["Result: 42"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.staticTexts.matching(identifier: "flash-calculator-result").count, 1)
        #else
        throw XCTSkip("Run on a fresh disposable iPhone Simulator")
        #endif
    }
}
