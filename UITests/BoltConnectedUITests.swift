import XCTest

@MainActor
final class BoltConnectedUITests: XCTestCase {
    func testModelPresentResearchAndOffline() {
        let app = XCUIApplication()
        app.launch()
        let input = app.descendants(matching:.any)["bolt-question"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout:20))
        input.tap()
        input.typeText("Water tower")
        let lookup = app.buttons["Research on Wikipedia"]
        XCTAssertTrue(lookup.isEnabled, "Bundled model must be present and the actual globe must be usable")
        lookup.tap()
        let online = app.staticTexts.containing(NSPredicate(format:"label CONTAINS[c] %@", "Online references")).firstMatch
        XCTAssertTrue(online.waitForExistence(timeout:200), "Live reference lookup and model synthesis did not finish")
        let cite = app.links.containing(NSPredicate(format:"label CONTAINS[c] %@", "Water tower")).firstMatch
        XCTAssertTrue(cite.waitForExistence(timeout:20), "The actual result must show a relevant source")
        let sourced = app.staticTexts.containing(NSPredicate(format:"label MATCHES[c] %@", #"(?s).*(stores|storage|hold|supply).*(\[[123]\]).*"#)).firstMatch
        XCTAssertTrue(sourced.exists, "The model must answer with content about storage and a real citation number")
        snapshot("Bolt-Model-Present-Research")

        app.buttons["Tools and setup"].tap()
        app.buttons["Switch to Offline"].tap()
        let off = app.staticTexts.containing(NSPredicate(format:"label CONTAINS %@", "Offline ·")).firstMatch
        XCTAssertTrue(off.waitForExistence(timeout:10))
        input.tap()
        input.typeText("Water tower")
        app.buttons["Answer without web sources"].tap()
        let noSource = app.staticTexts.containing(NSPredicate(format:"label BEGINSWITH %@", "No live sources.")).firstMatch
        XCTAssertTrue(noSource.waitForExistence(timeout:200), "Offline must keep local inference available")
        snapshot("Bolt-Model-Present-Offline")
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
        snapshot("Bolt-Windows-Pairing")
    }

    private func snapshot(_ name: String) {
        let attachment = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
