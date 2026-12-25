import XCTest

final class ExportUITests: XCTestCase {
    @MainActor
    func testExportingOffersTheFileToShare() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestingInMemoryStore", "-seedSampleCatalog", "-uiTestingSeedCovers"]
        app.launch()
        let settings = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        settings.tap()

        let row = app.buttons["settings.export"]
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        row.tap()

        let share = app.buttons["export.share"]
        XCTAssertTrue(share.waitForExistence(timeout: 30))
        // Years only in the app: the dated file name stays off the screen.
        XCTAssertTrue(app.staticTexts["Export ready"].exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(
            format: "label CONTAINS %@", "ContentManager-")).firstMatch.exists)
        share.tap()
        XCTAssertTrue(app.descendants(matching: .any)["ActivityListView"].waitForExistence(timeout: 30))
        // The sheet is in the accessibility tree before it has finished sliding in.
        Thread.sleep(forTimeInterval: 3)
        snapshot(app, named: "08-Export-Share")
    }

    @MainActor
    func testAFailedExportSaysSo() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestingInMemoryStore", "-uiTestingExportFails"]
        app.launch()
        let settings = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        settings.tap()

        let row = app.buttons["settings.export"]
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        row.tap()

        let message = app.staticTexts["Couldn't export the catalog."]
        XCTAssertTrue(message.waitForExistence(timeout: 15))
        app.buttons["Done"].tap()
        XCTAssertTrue(message.waitForNonExistence(timeout: 15))
    }
}
