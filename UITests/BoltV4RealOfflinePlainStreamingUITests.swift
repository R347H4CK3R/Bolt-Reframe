import XCTest
import Foundation

@MainActor
final class BoltV4RealOfflinePlainStreamingUITests: XCTestCase {
    private let finishPrompt = "Write six short lines of plain prose about the amber window of a lighthouse in winter."
    private let stopPrompt = "Write twelve short lines of plain prose describing an evening walk along a snowy beach."

    func testRealPartialCompletesAndReopens() throws {
        phase("finish-start")
        let app = try start(finishPrompt, namespaceKey: "BOLT_STREAM_FINISH_ID")
        defer { app.terminate() }
        try requirePartial(app)
        let origins = app.descendants(matching: .any).matching(identifier: "bolt-answer-origin")
        phase("finish-origin-wait")
        XCTAssertTrue(origins.firstMatch.waitForExistence(timeout: 50))
        phase("finish-origin-present")
        XCTAssertEqual(origins.count, 1)
        XCTAssertEqual(origins.firstMatch.label, "On this iPhone")
        phase("finish-origin-valid")
        XCTAssertTrue(app.buttons["Send message"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Offline reply in progress"].exists)
        XCTAssertFalse(app.buttons["Stop generating"].exists)
        phase("finish-idle-clean")
        phase("finish-reply-read-start")
        let reply = try replyText(app, prompt: finishPrompt, origin: "On this iPhone")
        phase("finish-reply-read")
        phase("finish-authoritative")
        phase("finish-relaunch-start")
        app.terminate()
        app.launch()
        phase("finish-relaunch-return")
        XCTAssertTrue(app.staticTexts[finishPrompt].waitForExistence(timeout: 15))
        phase("finish-reopened-question")
        XCTAssertEqual(origins.count, 1)
        XCTAssertEqual(try replyText(app, prompt: finishPrompt, origin: "Saved reply"), reply)
        XCTAssertFalse(app.staticTexts["Offline reply in progress"].exists)
        phase("finish-reopened")
        let receipt = XCTAttachment(string: reply)
        receipt.name = "bolt-finished-reply"
        receipt.lifetime = .keepAlways
        add(receipt)
    }

    func testRealPartialStopsAndDoesNotReopen() throws {
        phase("stop-start")
        let app = try start(stopPrompt, namespaceKey: "BOLT_STREAM_STOP_ID")
        defer { app.terminate() }
        try requirePartial(app)
        let stop = app.buttons["Stop generating"]
        XCTAssertTrue(stop.isHittable, "The live generation did not remain stoppable.")
        stop.tap()
        XCTAssertTrue(app.buttons["Send message"].waitForExistence(timeout: 25))
        XCTAssertFalse(app.staticTexts["Offline reply in progress"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["bolt-answer-origin"].exists)
        phase("stop-idle")
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts[stopPrompt].waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts["Offline reply in progress"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["bolt-answer-origin"].exists)
        phase("stop-reopened")
        app.buttons["bolt-temporary-chat"].tap()
        XCTAssertTrue(app.navigationBars["Temporary Chat"].waitForExistence(timeout: 12))
        XCTAssertFalse(app.staticTexts[stopPrompt].isHittable)
        XCTAssertFalse(app.staticTexts["Offline reply in progress"].isHittable)
    }

    private func start(_ prompt: String, namespaceKey: String) throws -> XCUIApplication {
        continueAfterFailure = false
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(env["BOLT_REAL_STREAM_RUN"] == "1", "Requires the dedicated real-model fixture.")
        let id = try XCTUnwrap(env[namespaceKey])
        XCTAssertNotNil(UUID(uuidString: id))
        XCTAssertNotEqual(env["BOLT_STREAM_FINISH_ID"], env["BOLT_STREAM_STOP_ID"])
        let app = XCUIApplication()
        app.launchArguments = ["-bolt.connection.mode", "offline"]
        app.launchEnvironment["BOLT_CHAT_TEST_NAMESPACE"] = id
        app.launchEnvironment["BOLT_INFERENCE_PROBE"] = "1"
        app.launch()
        let input = app.descendants(matching: .any)["bolt-question"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 25))
        let mode = app.buttons["bolt-connection-toggle"]
        XCTAssertTrue(mode.waitForExistence(timeout: 10))
        XCTAssertEqual(mode.label, "Switch to Auto")
        phase("offline-ready")
        input.tap()
        input.typeText(prompt)
        app.buttons["bolt-setup-menu"].tap()
        let route = app.buttons["bolt-offline-plain-choice"]
        XCTAssertTrue(route.waitForExistence(timeout: 12))
        XCTAssertTrue(route.isEnabled)
        phase("route-ready")
        route.tap()
        let confirm = app.buttons["Send this message as offline plain chat"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 12))
        confirm.tap()
        phase("confirmed")
        return app
    }

    private func requirePartial(_ app: XCUIApplication) throws {
        XCTAssertTrue(app.buttons["Stop generating"].waitForExistence(timeout: 10))
        phase("stop-visible")
        // The production caption exists only when the gate accepts nonempty runtime output.
        XCTAssertTrue(app.staticTexts["Offline reply in progress"].waitForExistence(timeout: 110))
        XCTAssertTrue(app.buttons["Stop generating"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["bolt-answer-origin"].exists)
        phase("partial-visible")
    }

    private func phase(_ marker: String) {
        FileHandle.standardOutput.write(Data("BOLT_TEST_PHASE \(marker)\n".utf8))
    }

    private func replyText(_ app: XCUIApplication, prompt: String, origin: String) throws -> String {
        let originElement = app.descendants(matching: .any)["bolt-answer-origin"].firstMatch
        XCTAssertEqual(originElement.label, origin)
        let transcript = app.scrollViews["bolt-chat-transcript"]
        let labels = transcript.staticTexts.allElementsBoundByIndex.map(\.label)
        let originIndex = try XCTUnwrap(labels.firstIndex(of: origin))
        let reply = try XCTUnwrap(labels.dropFirst(originIndex + 1).first)
        XCTAssertFalse(reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        XCTAssertNotEqual(reply, prompt)
        XCTAssertFalse(["You", "Bolt", "Offline reply in progress"].contains(reply))
        XCTAssertEqual(labels.filter { $0 == reply }.count, 1)
        return reply
    }
}
