import XCTest

@MainActor
final class BoltChatUsabilityUITests: XCTestCase {
    func testChatSurvivesRestartReopensAndExportsToFiles() {
        let app = XCUIApplication()
        app.launchEnvironment["BOLT_CHAT_TEST_NAMESPACE"] = UUID().uuidString
        app.launch()
        let toggle = app.buttons["bolt-connection-toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 15))
        if toggle.label == "Work offline" { toggle.tap() }
        let query = "latest GitHub release hashicorp/terraform"
        let input = app.descendants(matching: .any)["bolt-question"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 10))
        input.tap()
        input.typeText(query)
        let send = app.buttons["Send message"]
        XCTAssertTrue(send.isEnabled)
        send.tap()
        let answer = app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] %@", "verify the latest release")).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 15))

        app.terminate()
        app.launch()
        XCTAssertTrue(answer.waitForExistence(timeout: 15), "Saved conversation must reappear after app restart")
        app.buttons["bolt-chat-history"].tap()
        let newChat = app.buttons["bolt-history-new-chat"]
        XCTAssertTrue(newChat.waitForExistence(timeout: 10))
        newChat.tap()
        XCTAssertFalse(answer.exists)
        app.buttons["bolt-chat-history"].tap()
        let saved = app.buttons.containing(.staticText, identifier: query).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 10))
        let history = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        history.name = "Bolt-021-Chat-History"
        history.lifetime = .keepAlways
        add(history)
        saved.tap()
        XCTAssertTrue(answer.waitForExistence(timeout: 10))
        let export = app.buttons["bolt-export-chat"].firstMatch
        XCTAssertTrue(export.waitForExistence(timeout: 10))
        export.tap()
        let save = app.buttons["Save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 12), "Export must open iOS Files")
        let files = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        files.name = "Bolt-021-Files-Export"
        files.lifetime = .keepAlways
        add(files)
    }

    func testImageStudioCreatesArtworkFromChat() {
        let app = XCUIApplication()
        app.launchArguments.append("--bolt-ephemeral-chat")
        app.launch()
        let input = app.descendants(matching: .any)["bolt-question"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 15))
        input.tap()
        input.typeText("Generate a purple galaxy image")
        let send = app.buttons["Send message"]
        XCTAssertTrue(send.isEnabled)
        send.tap()
        let studio = app.buttons["Open Image Studio"].firstMatch
        XCTAssertTrue(studio.waitForExistence(timeout: 10))
        studio.tap()
        let generate = app.buttons["Generate"].firstMatch
        if generate.waitForExistence(timeout: 8) && !app.buttons["Share PNG"].exists { generate.tap() }
        XCTAssertTrue(app.buttons["Share PNG"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Share SVG"].exists)
        let art = app.images.matching(NSPredicate(format: "label CONTAINS[c] %@", "artwork")).firstMatch
        XCTAssertTrue(art.exists)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "Bolt-021-Offline-Image-Studio"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
