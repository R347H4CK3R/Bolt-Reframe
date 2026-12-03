import XCTest

@MainActor
final class BoltChatUsabilityUITests: XCTestCase {
    func testSwitchingOfflineWhileSearchingDiscardsTheWebReply() {
        let app = XCUIApplication()
        app.launchArguments += ["--bolt-ephemeral-chat", "--bolt-wiki-delayed-fixture", "-bolt.connection.mode", "auto"]
        app.launch()
        let input = app.descendants(matching:.any)["bolt-question"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout:15))
        input.tap()
        input.typeText("Synthetic lighthouse")
        let search = app.buttons["bolt-research-action"]
        search.tap()
        XCTAssertTrue(app.staticTexts["bolt-active-search-status"].waitForExistence(timeout:2))
        app.buttons["bolt-mode-offline"].tap()
        let stopped = app.staticTexts.containing(NSPredicate(format:"label CONTAINS %@", "Search stopped. No web result was used.")).firstMatch
        XCTAssertTrue(stopped.waitForExistence(timeout:9))
        XCTAssertEqual(input.value as? String,"Synthetic lighthouse","A canceled search restores the question to the composer")
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format:"label CONTAINS %@", "Delayed fixture only")).firstMatch.exists)
        XCTAssertFalse(search.isEnabled)
        XCTAssertTrue(app.staticTexts["bolt-mode-current"].label.contains("Offline is on"))
    }

    func testSwitchingOfflineRestoresCanceledReleaseQuestion() {
        let app = XCUIApplication()
        app.launchArguments += ["--bolt-ephemeral-chat", "--bolt-release-delayed-fixture", "-bolt.connection.mode", "auto"]
        app.launch()
        let input = app.descendants(matching:.any)["bolt-question"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout:15))
        input.tap()
        let query = "latest GitHub release hashicorp/terraform"
        input.typeText(query)
        let search = app.buttons["bolt-research-action"]
        search.tap()
        XCTAssertTrue(app.staticTexts["bolt-active-search-status"].waitForExistence(timeout:3))
        app.buttons["bolt-mode-offline"].tap()
        let stopped = app.staticTexts.containing(NSPredicate(format:"label CONTAINS %@", "Release check stopped. No web result was used.")).firstMatch
        XCTAssertTrue(stopped.waitForExistence(timeout:6))
        XCTAssertEqual(input.value as? String,query)
        XCTAssertFalse(search.isEnabled)
        XCTAssertTrue(app.staticTexts["bolt-mode-current"].label.contains("Offline is on"))
    }

    func testNoConnectionExplainsSearchAndSendStillAnswersLocally() {
        let app = XCUIApplication()
        app.launchArguments += ["--bolt-ephemeral-chat", "--bolt-wiki-no-connection-fixture", "-bolt.connection.mode", "auto",
                                "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityM"]
        app.launch()
        let input = app.descendants(matching:.any)["bolt-question"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout:15))
        input.tap()
        input.typeText("Synthetic lighthouse")
        let search = app.buttons["bolt-research-action"]
        XCTAssertTrue(search.isHittable)
        XCTAssertTrue(app.buttons["Send message"].isHittable)
        search.tap()
        let failure = app.staticTexts.containing(NSPredicate(format:"label CONTAINS %@", "Internet unavailable or Wikipedia couldn’t be reached.")).firstMatch
        XCTAssertTrue(failure.waitForExistence(timeout:30))
        input.tap()
        input.typeText("What mode are you in?")
        app.buttons["Send message"].tap()
        let local = app.staticTexts.containing(NSPredicate(format:"label BEGINSWITH %@", "You are in Auto mode.")).firstMatch
        XCTAssertTrue(local.waitForExistence(timeout:15))
    }

    func testAnswerOriginsAndVisibleActions() {
        let app = XCUIApplication()
        app.launchArguments.append("--bolt-ephemeral-chat")
        app.launch()
        let offline = app.buttons["bolt-mode-offline"]
        XCTAssertTrue(offline.waitForExistence(timeout:15))
        let search = app.buttons["bolt-research-action"]
        let composer = app.descendants(matching:.any)["bolt-question"].firstMatch
        offline.tap()
        XCTAssertTrue(search.exists)
        composer.tap()
        composer.typeText("What mode are you in?")
        XCTAssertFalse(search.isEnabled)
        app.buttons["Send message"].tap()
        let local = app.staticTexts.matching(identifier:"bolt-answer-origin").matching(NSPredicate(format:"label CONTAINS %@", "On this iPhone")).firstMatch
        XCTAssertTrue(local.waitForExistence(timeout:8))
        app.buttons["bolt-mode-online"].tap()
        composer.tap()
        composer.typeText("What is a lighthouse?")
        XCTAssertTrue(search.isEnabled, "Auto exposes a distinct explicit web action without sending the draft")
    }

    func testComposerModeShowsActualStateAndStaysVisibleInChat() {
        let app = XCUIApplication()
        app.launchArguments.append("--bolt-ephemeral-chat")
        app.launch()
        let offline = app.buttons["bolt-mode-offline"]
        XCTAssertTrue(offline.waitForExistence(timeout: 15))
        let auto = app.buttons["bolt-mode-online"]
        let status = app.staticTexts["bolt-mode-current"]
        let composer = app.descendants(matching: .any)["bolt-question"].firstMatch
        offline.tap()
        XCTAssertTrue(status.label.contains("No internet requests"))
        composer.tap()
        composer.typeText("How do I exit offline mode?")
        app.buttons["Send message"].tap()
        let offlineReply = app.staticTexts.containing(NSPredicate(format:"label BEGINSWITH %@", "You are in Offline mode.")).firstMatch
        XCTAssertTrue(offlineReply.waitForExistence(timeout:8))
        XCTAssertTrue(offlineReply.label.contains("Tap Auto above the message box"))
        XCTAssertTrue(status.label.contains("No internet requests"), "Help must not change modes automatically")
        XCTAssertTrue(auto.isHittable)
        auto.tap()
        XCTAssertTrue(status.label.contains("Auto is on"))
        composer.tap()
        composer.typeText("Are you in auto mode?")
        app.buttons["Send message"].tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format:"label BEGINSWITH %@", "You are in Auto mode.")).firstMatch.waitForExistence(timeout:8))
        XCTAssertTrue(offline.isHittable)
    }

    func testYouTubeGuidanceClarifiesYtDlpWithoutClaimingExecution() {
        let app = XCUIApplication()
        app.launchArguments.append("--bolt-ephemeral-chat")
        app.launch()
        let toggle = app.buttons["bolt-connection-toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 15))
        if toggle.label == "Switch to Offline" { toggle.tap() }
        let input = app.descendants(matching: .any)["bolt-question"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 10))
        let send = app.buttons["Send message"]
        for (question, snippet) in [
            ("How do I export a YouTube video I own as MP4?", "YouTube Studio"),
            ("What is yt-dlp?", "doesn’t run yt-dlp")
        ] {
            input.tap()
            input.typeText(question)
            XCTAssertTrue(send.isEnabled)
            send.tap()
            let reply = app.staticTexts.containing(NSPredicate(format: "label CONTAINS[c] %@", snippet)).firstMatch
            XCTAssertTrue(reply.waitForExistence(timeout: 8), "Missing expected answer to \(question)")
        }
    }

    func testSwipeDownDismissesChatKeyboardWithoutLosingDraft() {
        let app = XCUIApplication()
        app.launchArguments.append("--bolt-ephemeral-chat")
        app.launch()
        let composer = app.descendants(matching: .any)["bolt-question"].firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 15))
        composer.tap()
        composer.typeText("My unfinished draft")
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 8))
        let transcript = app.scrollViews["bolt-chat-transcript"]
        XCTAssertTrue(transcript.waitForExistence(timeout: 8))
        let origin = transcript.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.18))
        let destination = app.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.89))
        origin.press(forDuration: 0.05, thenDragTo: destination)
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: keyboard)
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 8), .completed)
        XCTAssertEqual(composer.value as? String, "My unfinished draft")
    }

    func testChatSurvivesRestartReopensAndExportsToFiles() throws {
        let app = XCUIApplication()
        app.launchEnvironment["BOLT_CHAT_TEST_NAMESPACE"] = UUID().uuidString
        app.launch()
        let toggle = app.buttons["bolt-connection-toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 15))
        if toggle.label == "Switch to Offline" { toggle.tap() }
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
        let preview = app.staticTexts["bolt-export-preview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 12), "Export must open its transcript preview")
        XCTAssertTrue(preview.label.contains(query), "Export must contain the reopened transcript")
        let saveToFiles = app.buttons["bolt-export-save-files"]
        XCTAssertTrue(saveToFiles.isHittable)
        saveToFiles.tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let save = app.buttons.matching(NSPredicate(format: "label IN %@", ["Save", "Move", "Copy"])).firstMatch
        let outside = springboard.buttons.matching(NSPredicate(format: "label IN %@", ["Save", "Move", "Copy"])).firstMatch
        // The system picker can appear in either process, including while XCTest
        // is querying the other one. Poll both within one bounded deadline.
        let deadline = Date().addingTimeInterval(25)
        var readyButton: XCUIElement?
        repeat {
            if save.exists && save.isHittable { readyButton = save; break }
            if outside.exists && outside.isHittable { readyButton = outside; break }
            RunLoop.current.run(until: Date().addingTimeInterval(0.20))
        } while Date() < deadline
        let destinationButton = try XCTUnwrap(readyButton,
                                              "Save to Files must open a usable system document picker")
        let files = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        files.name = "Bolt-021-Files-Export"
        files.lifetime = .keepAlways
        add(files)
        destinationButton.tap()
        // Check the FileDocument export completion callback, not just picker presentation.
        XCTAssertTrue(app.staticTexts["Chat saved to Files."].waitForExistence(timeout: 15),
                      "iOS must confirm the document export completed")
        let completion = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        completion.name = "Bolt-021-Files-Saved"
        completion.lifetime = .keepAlways
        add(completion)
    }

    func testStudioSeparatesDraftingFromStillImageTools() {
        let app = XCUIApplication()
        app.launchArguments.append("--bolt-ephemeral-chat")
        app.launch()
        let toolbox = app.tabBars.buttons["Toolbox"]
        XCTAssertTrue(toolbox.waitForExistence(timeout: 15))
        toolbox.tap()
        let studio = app.buttons["bolt-open-studio"]
        XCTAssertTrue(studio.waitForExistence(timeout: 12))
        studio.tap()
        XCTAssertTrue(app.navigationBars["Studio"].waitForExistence(timeout: 10))
        let modes = app.segmentedControls.firstMatch
        for mode in ["Write", "Code", "Prompts"] {
            XCTAssertTrue(modes.buttons[mode].exists)
        }
        let proof = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        proof.name = "Bolt-021-Studio-Modes"
        proof.lifetime = .keepAlways
        add(proof)
        let photo = app.buttons["bolt-studio-ai-photo"]
        XCTAssertTrue(photo.waitForExistence(timeout: 10))
        photo.tap()
        XCTAssertTrue(app.navigationBars["AI Photo"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["bolt-photo-choose-model"].exists)
        let generation = app.buttons["bolt-photo-generate"]
        for _ in 0..<2 where !generation.exists { app.swipeUp() }
        XCTAssertTrue(generation.exists)
        XCTAssertFalse(generation.isEnabled)
    }

    func testComputerUseSkillOpensWindowsPairing() {
        let app = XCUIApplication()
        app.launchArguments.append("--bolt-ephemeral-chat")
        app.launch()
        let toolbox = app.tabBars.buttons["Toolbox"]
        XCTAssertTrue(toolbox.waitForExistence(timeout: 15))
        toolbox.tap()
        let skills = app.buttons["bolt-open-skills"]
        XCTAssertTrue(skills.waitForExistence(timeout: 10))
        skills.tap()
        let computer = app.buttons["bolt-skill-computer"]
        XCTAssertTrue(computer.waitForExistence(timeout: 10))
        computer.tap()
        XCTAssertTrue(app.navigationBars["Windows PC"].waitForExistence(timeout: 10))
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
        let art = app.images["Orchid Space artwork"].firstMatch
        XCTAssertTrue(art.waitForExistence(timeout: 14), "The exact chat prompt must reach the studio and render automatically")
        XCTAssertTrue(app.buttons["Share PNG"].exists)
        XCTAssertTrue(app.buttons["Share SVG"].exists)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "Bolt-021-Offline-Image-Studio"
        attachment.lifetime = .keepAlways
        add(attachment)
        let addShot = app.buttons["Add to storyboard"]
        for _ in 0..<3 where !(addShot.exists && addShot.isHittable) { app.swipeUp() }
        XCTAssertTrue(addShot.isHittable)
        addShot.tap()
        let board = app.buttons["bolt-open-storyboard"]
        if !board.isHittable { app.swipeUp() }
        board.tap()
        let summary = app.staticTexts["bolt-storyboard-summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 12))
        XCTAssertTrue(summary.label.hasPrefix("1 of 6 shots"))
        let play = app.buttons["Play preview"]
        XCTAssertTrue(play.isEnabled)
        play.tap()
        XCTAssertTrue(app.images["Storyboard shot preview"].waitForExistence(timeout: 8))
        let story = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        story.name = "Bolt-021-Image-Storyboard"
        story.lifetime = .keepAlways
        add(story)
        let stop = app.buttons["Stop"]
        if stop.exists && stop.isHittable { stop.tap() }
        let render = app.buttons["bolt-render-mp4"]
        for _ in 0..<5 where !(render.exists && render.isHittable) { app.swipeUp() }
        XCTAssertTrue(render.isHittable)
        render.tap()
        let share = app.buttons["bolt-share-mp4"]
        XCTAssertTrue(share.waitForExistence(timeout: 40), "Only a validated H.264 MP4 may expose the share action")
        let video = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        video.name = "Bolt-021-Storyboard-MP4"
        video.lifetime = .keepAlways
        add(video)
    }
}
