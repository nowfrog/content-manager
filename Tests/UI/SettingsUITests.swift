import XCTest

final class SettingsUITests: XCTestCase {
    @MainActor
    private func launchToSettings() -> XCUIApplication {
        let app = XCUIApplication(); app.launchArguments = ["-resetKeychainForUITests"]; app.launch()
        app.buttons["home.settings"].tap()
        return app
    }

    @MainActor
    private func saveKey(_ id: String, in app: XCUIApplication) {
        app.buttons["settings.key.\(id)"].tap()
        let field = app.secureTextFields["settings.key.editor"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap(); field.typeText("  test-key \n")
        let save = app.buttons["settings.key.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()
    }

    @MainActor
    private func expectStatus(_ id: String, _ expected: String, in app: XCUIApplication) {
        let status = app.staticTexts["settings.key.\(id).status"]
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        let predicate = NSPredicate(format: "label == %@", expected)
        let exp = XCTNSPredicateExpectation(predicate: predicate, object: status)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 5), .completed,
                       "status of \(id) was \(status.label), expected \(expected)")
    }

    @MainActor
    func testSettingsShowsAllKeysNotSet() {
        let app = launchToSettings()
        for id in ["tmdbReadAccessToken", "igdbClientID", "igdbClientSecret", "comicVineAPIKey"] {
            expectStatus(id, "Not set", in: app)
        }
        XCTAssertTrue(app.staticTexts["settings.version"].label.hasPrefix("0.1.0"))
        snapshot(app, named: "03-Settings")
    }

    @MainActor
    func testSavingAKeyMarksItSet() {
        let app = launchToSettings()
        saveKey("comicVineAPIKey", in: app)
        expectStatus("comicVineAPIKey", "Set", in: app)
    }

    @MainActor
    func testClearingAKeyMarksItNotSet() {
        let app = launchToSettings()
        saveKey("comicVineAPIKey", in: app)
        expectStatus("comicVineAPIKey", "Set", in: app)
        app.buttons["settings.key.comicVineAPIKey"].tap()
        let clear = app.buttons["settings.key.clear"]
        XCTAssertTrue(clear.waitForExistence(timeout: 5))
        clear.tap()
        expectStatus("comicVineAPIKey", "Not set", in: app)
    }
}
