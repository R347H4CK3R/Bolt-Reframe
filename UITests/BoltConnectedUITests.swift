import XCTest

@MainActor
final class BoltConnectedUITests: XCTestCase {
    func testLiveReferenceAppearsWithoutWaitingForQwen() {
        let app = XCUIApplication()
        app.launchArguments.append("--bolt-ephemeral-chat")
        app.launch()
        let auto = app.buttons["bolt-connection-toggle"]
        XCTAssertTrue(ready(auto))
        if auto.label == "Go online" { auto.tap() }
        let input = app.descendants(matching:.any)["bolt-question"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout:20))
        XCTAssertTrue(ready(input), "Web questions must be editable without importing Qwen")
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
        app.launchArguments.append("--bolt-ephemeral-chat")
        app.launch()
        let offline = app.buttons["bolt-connection-toggle"]
        XCTAssertTrue(ready(offline))
        if offline.label == "Work offline" { offline.tap() }
        XCTAssertTrue(app.buttons["bolt-connection-toggle"].label.contains("Go online"))
        let input = app.descendants(matching:.any)["bolt-question"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout:15))
        input.tap()
        input.typeText("latest GitHub release hashicorp/terraform")
        let send = app.buttons["Send message"]
        XCTAssertTrue(ready(send), "Public release queries must work without Qwen")
        send.tap()
        let noSource = app.staticTexts.containing(NSPredicate(format:"label CONTAINS[c] %@", "can’t verify the latest release without GitHub")).firstMatch
        XCTAssertTrue(noSource.waitForExistence(timeout:14))
        snapshot("Bolt-Explicit-Offline")
        let auto = app.buttons["bolt-connection-toggle"]
        XCTAssertTrue(ready(auto))
        XCTAssertEqual(auto.label, "Go online")
        auto.tap()
        XCTAssertTrue(noSource.exists)
    }

    func testWindowsPairingEntryIsReachable() {
        let app = XCUIApplication()
        app.launchArguments.append("--bolt-ephemeral-chat")
        app.launch()
        app.tabBars.buttons["Toolbox"].tap()
        let link = app.buttons["Windows PC"]
        XCTAssertTrue(link.waitForExistence(timeout:10))
        link.tap()
        XCTAssertTrue(app.secureTextFields["Private pairing key"].waitForExistence(timeout:10))
        XCTAssertTrue(app.textFields["desktop.example.ts.net"].exists)
        snapshot("Bolt-Windows-Pairing-Verified-Entry")
    }

    private func ready(_ item: XCUIElement, timeout: TimeInterval = 20) -> Bool {
        let usable = NSPredicate(format: "exists == true AND hittable == true AND enabled == true")
        let expectation = XCTNSPredicateExpectation(predicate: usable, object: item)
        return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
    }

    private func snapshot(_ name: String) {
        let a = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
