import XCTest

final class ImportUITests: XCTestCase {
    /// Taps Settings › Import, which with this launch argument takes a generated file
    /// instead of showing the file picker.
    @MainActor
    private func startImport(in app: XCUIApplication) -> XCUIElement {
        let row = app.buttons["settings.import"]
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        row.tap()
        let merge = app.buttons["Merge"].firstMatch
        XCTAssertTrue(merge.waitForExistence(timeout: 15))
        return merge
    }

    @MainActor
    func testMergingAnExportAddsItsItems() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestingInMemoryStore", "-uiTestingImportFixture"]
        app.launch()
        let settings = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        settings.tap()

        var merge = startImport(in: app)
        XCTAssertTrue(app.buttons["Replace Catalog"].firstMatch.exists)
        XCTAssertTrue(app.staticTexts[
            "This deletes every item now in the catalog and replaces it with the file's contents."
        ].firstMatch.exists)
        snapshot(app, named: "07-Import-Choice")
        merge.tap()

        let first = app.alerts["Imported 3 items"]
        XCTAssertTrue(first.waitForExistence(timeout: 30))
        snapshot(app, named: "07b-Import-Result")
        first.buttons["OK"].tap()

        merge = startImport(in: app)
        merge.tap()
        let second = app.alerts["Imported 0 items"]
        XCTAssertTrue(second.waitForExistence(timeout: 30))
        XCTAssertTrue(second.staticTexts["3 duplicates skipped"].exists)
        second.buttons["OK"].tap()

        app.tabBars.buttons["Library"].tap()
        for (id, section, title) in [("books", "Books", "Fixture Book"),
                                     ("movies", "Movies", "Fixture Movie"),
                                     ("videogames", "Videogames", "Fixture Game")] {
            let tile = app.buttons["home.section.\(id)"]
            XCTAssertTrue(tile.waitForExistence(timeout: 15))
            tile.tap()
            let bar = app.navigationBars[section]
            XCTAssertTrue(bar.waitForExistence(timeout: 15))
            let cell = app.buttons.matching(NSPredicate(
                format: "identifier BEGINSWITH %@ AND label BEGINSWITH %@", "grid.item.", title)).firstMatch
            XCTAssertTrue(cell.waitForExistence(timeout: 15), "\(title) missing in \(section)")
            XCTAssertEqual(cellLabels(in: app).count, 1)
            bar.buttons.element(boundBy: 0).tap()
        }
    }
}
