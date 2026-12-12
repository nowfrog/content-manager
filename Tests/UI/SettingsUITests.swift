import XCTest

final class SettingsUITests: XCTestCase {
    @MainActor
    func testSettingsShowsAllKeysNotSet() {
        let app = XCUIApplication(); app.launchArguments = ["-resetKeychainForUITests"]; app.launch()
        app.buttons["home.settings"].tap()
        for id in ["tmdbReadAccessToken", "igdbClientID", "igdbClientSecret", "comicVineAPIKey"] {
            let status = app.staticTexts["settings.key.\(id).status"]
            XCTAssertTrue(status.waitForExistence(timeout: 5))
            XCTAssertEqual(status.label, "Not set")
        }
        XCTAssertTrue(app.staticTexts["settings.version"].label.hasPrefix("0.1.0"))
        snapshot(app, named: "03-Settings")
    }

    @MainActor
    func testSavingAKeyMarksItSet() {
        let app = XCUIApplication(); app.launchArguments = ["-resetKeychainForUITests"]; app.launch()
        app.buttons["home.settings"].tap()
        app.buttons["settings.key.comicVineAPIKey"].tap()
        let field = app.secureTextFields["settings.key.editor"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap(); field.typeText("  test-key \n")
        app.buttons["settings.key.save"].tap()
        XCTAssertEqual(app.staticTexts["settings.key.comicVineAPIKey.status"].label, "Set")
    }
}
