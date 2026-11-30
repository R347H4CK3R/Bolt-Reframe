import XCTest

@MainActor
final class BoltArticleWatchUITests: XCTestCase {
    func testFollowOfflineThenRelaunchAndUnfollow() {
        let app = XCUIApplication()
        app.launchArguments = ["--bolt-article-offline-fixture", "-bolt.connection.mode", "offline"]
        app.launch()
        let follow = app.buttons["bolt-wiki-follow-3901"]
        if !follow.isHittable { app.swipeUp() }
        XCTAssertTrue(follow.waitForExistence(timeout: 15))
        XCTAssertTrue(follow.isEnabled)
        follow.tap()
        XCTAssertFalse(follow.isEnabled)

        app.terminate()
        app.launch()
        let tab = app.tabBars.buttons["Memory"]
        XCTAssertTrue(tab.waitForExistence(timeout: 15))
        tab.tap()
        let title = "Test article: coastal geology"
        let article = app.descendants(matching: .any)[title].firstMatch
        if !article.isHittable { app.swipeUp() }
        XCTAssertTrue(article.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Offline: no web checks."].exists)
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "Last edited:")).firstMatch.exists)
        let check = app.buttons["Check article now"]
        XCTAssertTrue(check.exists)
        XCTAssertFalse(check.isEnabled)

        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = "Bolt-Wikipedia-Watch-Offline-Simulator-Fixture"
        picture.lifetime = .keepAlways
        add(picture)

        let remove = app.buttons["Unfollow article"]
        if !remove.isHittable { app.swipeUp() }
        XCTAssertTrue(remove.waitForExistence(timeout: 10))
        remove.tap()
        XCTAssertTrue(article.waitForNonExistence(timeout: 10))
        app.terminate()
        app.launch()
        XCTAssertTrue(tab.waitForExistence(timeout: 15))
        tab.tap()
        XCTAssertTrue(app.descendants(matching: .any)["bolt-memory-editor"].firstMatch.waitForExistence(timeout: 10))
        app.swipeUp()
        XCTAssertFalse(app.buttons["Check article now"].exists)
        XCTAssertFalse(article.exists)
    }
}
