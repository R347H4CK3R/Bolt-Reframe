import XCTest

@MainActor
final class BoltConnectedUITests: XCTestCase {
    func testLiveReferenceAppearsWithoutWaitingForQwen() {
        let app = XCUIApplication()
        app.launch()
        let input = app.descendants(matching:.any)["bolt-question"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout:20))
        input.tap()
        input.typeText("Water tower")
        let lookup = app.buttons["Research on Wikipedia"]
        XCTAssertTrue(lookup.isEnabled)
        lookup.tap()
        let cited = app.staticTexts.containing(NSPredicate(format:"label CONTAINS[c] %@", "From Wikipedia: Water tower [1]")).firstMatch
        XCTAssertTrue(cited.waitForExistence(timeout:25),"Live cited evidence must be visible before any Qwen generation")
        XCTAssertTrue(app.buttons["Summarize sources locally"].exists)
        snapshot("Bolt-Immediate-Live-Wikipedia")
    }

    func testOfflineExplicitPublicQueryDoesNotPretend() {
        let app = XCUIApplication()
        app.launch()
        app.buttons["Tools and setup"].tap()
        app.buttons["Switch to Offline"].tap()
        let input = app.descendants(matching:.any)["bolt-question"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout:15))
        input.tap()
        input.typeText("latest GitHub release hashicorp/terraform")
        app.buttons["Send message"].tap()
        let noSource = app.staticTexts.containing(NSPredicate(format:"label CONTAINS[c] %@", "can’t verify the latest release without GitHub")).firstMatch
        XCTAssertTrue(noSource.waitForExistence(timeout:14))
        snapshot("Bolt-Explicit-Offline")
        app.buttons["Tools and setup"].tap()
        app.buttons["Switch to Auto"].tap()
        XCTAssertTrue(noSource.exists)
    }

    func testWindowsPairingEntryIsReachable() {
        let app = XCUIApplication()
        app.launch()
        app.tabBars.buttons["Toolbox"].tap()
        let link = app.buttons["Windows PC"]
        XCTAssertTrue(link.waitForExistence(timeout:10))
        link.tap()
        XCTAssertTrue(app.secureTextFields["Private pairing key"].waitForExistence(timeout:10))
        XCTAssertTrue(app.textFields["desktop.example.ts.net"].exists)
        snapshot("Bolt-Windows-Pairing-Verified-Entry")
    }

    private func snapshot(_ name: String) {
        let a = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
