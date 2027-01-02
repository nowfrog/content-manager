import XCTest

final class SettingsUITests: XCTestCase {
    @MainActor
    private func launchToSettings() -> XCUIApplication {
        let app = XCUIApplication(); app.launchArguments = ["-resetKeychainForUITests"]; app.launch()
        let tab = app.tabBars.buttons["Settings"]
        XCTAssertTrue(tab.waitForExistence(timeout: 15))
        tab.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 15))
        return app
    }

    /// Taps the field until it really has keyboard focus (the first tap can be lost while the sheet animates).
    @MainActor
    private func focus(_ field: XCUIElement) {
        for _ in 0..<4 {
            field.tap()
            let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: field)
            if XCTWaiter().wait(for: [focused], timeout: 3) == .completed { return }
        }
        XCTFail("settings.key.editor never received keyboard focus")
    }

    @MainActor
    private func saveKey(_ id: String, in app: XCUIApplication) {
        app.buttons["settings.key.\(id)"].tap()
        let field = app.secureTextFields["settings.key.editor"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        focus(field)
        field.typeText("  test-key \n")
        let save = app.buttons["settings.key.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()
    }

    @MainActor
    private func expectStatus(_ id: String, _ expected: String, in app: XCUIApplication) {
        let status = app.staticTexts["settings.key.\(id).status"]
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        // Usually it already says so; the waiter first looks after a second, and on a slow
        // runner that has run past the timeout.
        if status.label == expected { return }
        let predicate = NSPredicate(format: "label == %@", expected)
        let exp = XCTNSPredicateExpectation(predicate: predicate, object: status)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 5), .completed,
                       "status of \(id) was \(status.label), expected \(expected)")
    }

    @MainActor
    func testSettingsShowsAllKeysNotSet() {
        let app = launchToSettings()
        for id in ["tmdbReadAccessToken", "igdbClientID", "igdbClientSecret"] {
            expectStatus(id, "Not set", in: app)
        }
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "Comic Vine")).firstMatch.exists)
        snapshot(app, named: "03-Settings")
        // The version is the last row and can start below the screen.
        let version = app.staticTexts["settings.version"]
        if !version.exists { app.swipeUp() }
        XCTAssertTrue(version.label.hasPrefix("0.3.1"))
    }

    @MainActor
    func testReleaseNotificationsIsOnByDefault() {
        let app = launchToSettings()
        let toggle = app.switches["settings.releaseNotifications"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 15))
        XCTAssertEqual(toggle.value as? String, "1")
    }

    @MainActor
    func testDeleteContentDeletesTheChosenSection() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestingInMemoryStore", "-seedSampleCatalog"]
        app.launch()
        // The Library is left on the page of what is about to be deleted.
        let comics = app.buttons["home.section.comics"]
        XCTAssertTrue(comics.waitForExistence(timeout: 15))
        comics.tap()
        XCTAssertTrue(app.buttons["sectionhome.all"].waitForExistence(timeout: 15))
        app.tabBars.buttons["Settings"].tap()
        let row = app.buttons["settings.deleteContent"]
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        row.tap()

        let delete = app.buttons["deletecontent.delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 15))
        XCTAssertFalse(delete.isEnabled)
        app.buttons["deletecontent.section.comics"].tap()
        XCTAssertTrue(delete.isEnabled)
        delete.tap()
        XCTAssertTrue(app.staticTexts["Delete 7 items?"].waitForExistence(timeout: 15))
        snapshot(app, named: "19-Delete-Content")
        app.buttons["Delete 7 Items"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 15))

        app.tabBars.buttons["Library"].tap()
        XCTAssertTrue(comics.waitForExistence(timeout: 15))
        comics.tap()
        let all = app.buttons["sectionhome.all"]
        XCTAssertTrue(all.waitForExistence(timeout: 15))
        XCTAssertEqual(all.value as? String, "0")
    }

    @MainActor
    func testSavingAKeyMarksItSet() {
        let app = launchToSettings()
        saveKey("tmdbReadAccessToken", in: app)
        expectStatus("tmdbReadAccessToken", "Set", in: app)
    }

    @MainActor
    func testSaveIsDisabledWhenFieldIsEmpty() {
        let app = launchToSettings()
        app.buttons["settings.key.tmdbReadAccessToken"].tap()
        let save = app.buttons["settings.key.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        XCTAssertFalse(save.isEnabled)
    }

    @MainActor
    func testClearingAKeyMarksItNotSet() {
        let app = launchToSettings()
        saveKey("tmdbReadAccessToken", in: app)
        expectStatus("tmdbReadAccessToken", "Set", in: app)
        app.buttons["settings.key.tmdbReadAccessToken"].tap()
        let clear = app.buttons["settings.key.clear"]
        XCTAssertTrue(clear.waitForExistence(timeout: 5))
        clear.tap()
        expectStatus("tmdbReadAccessToken", "Not set", in: app)
    }
}
