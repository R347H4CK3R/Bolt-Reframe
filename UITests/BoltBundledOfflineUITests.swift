import XCTest

@MainActor
final class BoltBundledOfflineUITests: XCTestCase {
    func testEmbeddedModelCallsLocalCalculatorWithoutWeb() throws {
        let app = XCUIApplication()
        app.launch()

        let toggle = app.buttons["bolt-connection-toggle"]
        guard toggle.waitForExistence(timeout: 20) else { return XCTFail("Missing network mode control") }
        if toggle.label == "Work offline" { toggle.tap() }
        XCTAssertEqual(toggle.label, "Go online")

        let model = app.descendants(matching: .any)["bolt-status-card"].firstMatch
        let bundled = NSPredicate(format: "label CONTAINS %@", "BoltCore")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: bundled, object: model)], timeout: 20),
                       .completed, "The exact embedded model must be detected before the prompt")
        let input = app.descendants(matching: .any)["bolt-question"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 10))
        let question = "Use calculate to add 19 and 23."
        input.tap()
        input.typeText(question)
        XCTAssertEqual(input.value as? String, question)
        let send = app.buttons["Send message"]
        XCTAssertTrue(send.isEnabled)
        send.tap()

        let trace = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "calculate")).firstMatch
        XCTAssertTrue(trace.waitForExistence(timeout: 150), "The model must emit an actual calculator tool call")
        let complete = NSPredicate(format: "label CONTAINS %@", "35 bundled tools")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: complete, object: model)], timeout: 20),
                       .completed, "A completed inference must recognize the embedded tool manifest")
        trace.tap()
        XCTAssertTrue(app.staticTexts["42"].waitForExistence(timeout: 10), "The local calculator must return the exact result")
        XCTAssertEqual(toggle.label, "Go online")
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "Bolt-020-Actual-Bundled-Model-Offline-Tool"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
