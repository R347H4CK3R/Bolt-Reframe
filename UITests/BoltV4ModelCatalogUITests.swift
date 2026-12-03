import XCTest

final class BoltV4ModelCatalogUITests: XCTestCase {
    @MainActor
    func testSettingsOpensReviewedQwenCardWithoutDownloadControls() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        let more = app.tabBars.buttons["More"]
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        more.tap()
        let settings = app.navigationBars.buttons["bolt-v3-settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        let models = app.descendants(matching: .any)["bolt-v4-settings-models"].firstMatch
        let settingsList = app.collectionViews.firstMatch
        XCTAssertTrue(settingsList.waitForExistence(timeout: 8))
        for _ in 0..<3 where !models.isHittable { settingsList.swipeUp() }
        XCTAssertTrue(models.isHittable, "Settings must expose the Models row.")
        models.tap()

        let row = app.descendants(matching: .any)["bolt-v4-model-qwen3-4b-instruct-2507-q4-k-m"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Qwen3-4B-Instruct-2507"].exists)
        XCTAssertFalse(app.buttons["Download"].exists)
        row.tap()

        let bytes = app.descendants(matching: .any)["bolt-v4-model-stock-size"].firstMatch
        XCTAssertTrue(bytes.waitForExistence(timeout: 5))
        XCTAssertEqual(String(bytes.label.filter(\.isNumber)), "2497281120")
        let license = app.descendants(matching: .any)["bolt-v4-model-license"].firstMatch
        XCTAssertTrue(license.waitForExistence(timeout: 5))
        XCTAssertTrue(license.label.contains("Apache-2.0") || (license.value as? String)?.contains("Apache-2.0") == true)
        let consent = app.staticTexts["bolt-v4-model-read-only-consent"]
        XCTAssertTrue(consent.exists)
        XCTAssertTrue(consent.label.contains("Nothing is downloaded"))
        XCTAssertTrue(consent.label.contains("explicit approval"))
        XCTAssertFalse(app.buttons["Download"].exists)
        XCTAssertFalse(app.buttons["Install"].exists)
    }
}
