import XCTest

@MainActor
final class BoltVoiceMemoryUITests: XCTestCase {
    func testAnExplicitVoiceCorrectionSurvivesRelaunchInPrivateMemory() {
        let app = XCUIApplication()
        let correction = "For the fixture toolbox, say drawer two."
        app.launchArguments.append("--bolt-ephemeral-chat")
        app.launch()
        let mic = app.buttons["bolt-voice-toggle"]
        XCTAssertTrue(mic.waitForExistence(timeout: 15))
        let remember = app.buttons["bolt-save-voice-correction"]
        XCTAssertTrue(remember.waitForExistence(timeout: 10))
        remember.tap()
        let editor = app.descendants(matching: .any)["bolt-voice-correction-text"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        editor.tap()
        editor.typeText(correction)
        let save = app.buttons["bolt-confirm-voice-correction"]
        XCTAssertTrue(save.isHittable)
        save.tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 10))
        app.terminate()
        app.launchArguments.append("--bolt-ephemeral-chat")
        app.launch()
        let memory = app.tabBars.buttons["Memory"]
        XCTAssertTrue(memory.waitForExistence(timeout: 15))
        memory.tap()
        XCTAssertTrue(app.staticTexts[correction].waitForExistence(timeout: 10))
    }
}
