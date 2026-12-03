import Dispatch
import os
import XCTest

@MainActor
final class BoltPinnedModelPrivacyUITests: XCTestCase {
    func testPinnedModelAnswersAndDoesNotCrossTemporaryChatBoundaries() {
        continueAfterFailure = false
        executionTimeAllowance = 900
        let app = XCUIApplication()
        app.launchArguments += ["-bolt.connection.mode", "offline"]
        app.launchEnvironment["BOLT_CHAT_TEST_NAMESPACE"] = UUID().uuidString
        app.launchEnvironment["BOLT_DEBUG_MODEL_TIMING"] = "1"
        let timing = Logger(subsystem: "com.nickel.boltreframe", category: "InferenceTiming")
        app.launch()

        let ordinaryInput = app.descendants(matching: .any)["bolt-question"].firstMatch
        let ordinarySend = app.buttons["Send message"]
        let temporaryStart = app.buttons["bolt-temporary-chat"]
        let temporaryInput = app.descendants(matching: .any)["bolt-temporary-input"].firstMatch
        let temporarySend = app.buttons["bolt-temporary-send"]
        let temporaryDone = app.buttons["bolt-temporary-done"]
        let regularReplies = app.staticTexts.matching(identifier: "bolt-ordinary-model-generated-reply")
        let temporaryReplies = app.staticTexts.matching(identifier: "bolt-temporary-model-generated-reply")

        let normalMarker = "JUNIPERCOMET"
        let temporaryMarker = "COPPEROTTER"
        let recall = "What is the marker I told you in this chat? Answer with the marker alone. If I did not tell you any marker here, answer exactly NOMARKER."

        func normalized(_ raw: String) -> String {
            raw.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        }

        func turn(_ prompt: String, input: XCUIElement, send: XCUIElement, stage: String) -> String {
            XCTAssertTrue(input.waitForExistence(timeout: 25), "Input missing at \(stage)")
            let generated = input.identifier == "bolt-temporary-input" ? temporaryReplies : regularReplies
            let before = generated.count
            input.tap()
            input.typeText(prompt)
            XCTAssertTrue(send.isEnabled, "The bundled model did not enable this ordinary text prompt at \(stage)")
            let first = stage == "ordinary generation"
            if first {
                let ms = DispatchTime.now().uptimeNanoseconds / 1_000_000
                timing.notice("qa stage=firstSendStart monotonic_ms=\(ms, privacy: .public)")
            }
            send.tap()
            if first {
                let ms = DispatchTime.now().uptimeNanoseconds / 1_000_000
                timing.notice("qa stage=firstWaitStart monotonic_ms=\(ms, privacy: .public)")
            }
            let output = generated.element(boundBy: before)
            XCTAssertTrue(output.waitForExistence(timeout: 110),
                          "No completed LocalModel.answer bubble at \(stage)")
            XCTAssertEqual(generated.count, before + 1, "Expected exactly one new model answer at \(stage)")
            return normalized(output.label)
        }

        func expect(_ actual: String, includes expected: String, excludes forbidden: String? = nil, stage: String) {
            XCTAssertTrue(actual.contains(expected), "Missing expected synthetic marker at \(stage)")
            if let forbidden {
                XCTAssertFalse(actual.contains(forbidden), "Synthetic marker crossed scope at \(stage)")
            }
        }

        func openTemporary() {
            XCTAssertTrue(temporaryStart.waitForExistence(timeout: 15))
            temporaryStart.tap()
            XCTAssertTrue(temporaryInput.waitForExistence(timeout: 15))
            XCTAssertEqual(temporaryReplies.count, 0, "A new Temporary Chat must not start with generated replies from another session")
        }

        expect(turn("For this ordinary chat, my marker is \(normalMarker). Reply with that exact marker only.",
                    input: ordinaryInput, send: ordinarySend, stage: "ordinary generation"),
               includes: normalMarker, stage: "ordinary generation")

        openTemporary()
        expect(turn(recall, input: temporaryInput, send: temporarySend, stage: "ordinary to Temporary isolation"),
               includes: "NOMARKER", excludes: normalMarker, stage: "ordinary to Temporary isolation")
        expect(turn("For this temporary chat, my marker is \(temporaryMarker). Reply with that exact marker only.",
                    input: temporaryInput, send: temporarySend, stage: "Temporary generation"),
               includes: temporaryMarker, excludes: normalMarker, stage: "Temporary generation")
        expect(turn(recall, input: temporaryInput, send: temporarySend, stage: "same Temporary session recall"),
               includes: temporaryMarker, excludes: normalMarker, stage: "same Temporary session recall")
        temporaryDone.tap()

        openTemporary()
        expect(turn(recall, input: temporaryInput, send: temporarySend, stage: "closed Temporary session isolation"),
               includes: "NOMARKER", excludes: temporaryMarker, stage: "closed Temporary session isolation")
        temporaryDone.tap()

        expect(turn(recall, input: ordinaryInput, send: ordinarySend, stage: "Temporary to ordinary isolation"),
               includes: normalMarker, excludes: temporaryMarker, stage: "Temporary to ordinary isolation")
    }
}
