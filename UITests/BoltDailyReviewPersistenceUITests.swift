import XCTest

@MainActor
final class BoltDailyReviewPersistenceUITests: XCTestCase {
    // Run only on a fresh, disposable Simulator install. Do not seed the Daily
    // Review preference via launch arguments: that would mask real persistence.
    func testAutomaticReviewSwitchPersistsOffAndOnAcrossRelaunch() throws {
        #if targetEnvironment(simulator)
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--bolt-ephemeral-chat", "-bolt.connection.mode", "offline"]
        defer { app.terminate() }
        app.launch()

        var toggle = openDailyReview(in: app)
        expect(toggle, on: true)
        toggle.tap()
        expect(toggle, on: false)

        app.terminate()
        app.launch()
        toggle = openDailyReview(in: app)
        expect(toggle, on: false)
        toggle.tap()
        expect(toggle, on: true)

        app.terminate()
        app.launch()
        expect(openDailyReview(in: app), on: true)
        #else
        throw XCTSkip("Requires a fresh disposable iPhone Simulator.")
        #endif
    }

    private func openDailyReview(in app: XCUIApplication) -> XCUIElement {
        let home = app.tabBars.buttons["Home"]
        XCTAssertTrue(home.waitForExistence(timeout: 12), "Home tab did not appear")
        home.tap()
        let mode = app.staticTexts["bolt-home-current-mode"]
        XCTAssertTrue(mode.waitForExistence(timeout: 8), "Home connection state did not appear")
        XCTAssertEqual(mode.label, "Offline · no internet requests")

        let daily = app.buttons["Daily review"].firstMatch
        for _ in 0..<3 where !daily.isHittable { app.swipeUp() }
        XCTAssertTrue(daily.isHittable, "Home’s Daily review link was not tappable")
        daily.tap()
        XCTAssertTrue(app.navigationBars["Daily review"].waitForExistence(timeout: 8),
                      "Home did not open the real Daily Review page")

        let toggle = app.switches["bolt-daily-enabled"].firstMatch
        for _ in 0..<4 where !toggle.isHittable { app.swipeUp() }
        XCTAssertTrue(toggle.isHittable, "Daily Review automatic switch was not tappable")
        return toggle
    }

    private func expect(_ toggle: XCUIElement, on: Bool) {
        let expected = on ? "1" : "0"
        let state = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", expected),
                                               object: toggle)
        XCTAssertEqual(XCTWaiter.wait(for: [state], timeout: 5), .completed,
                       "Expected Daily Review to be \(on ? "on" : "off"), got \(String(describing: toggle.value))")
    }
}
