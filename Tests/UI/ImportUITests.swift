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

    /// Closes the result and waits for the screen under it to be usable again: a tap made
    /// while the progress screen is still going away is lost.
    @MainActor
    private func close(_ result: XCUIElement, in app: XCUIApplication) {
        result.buttons["OK"].tap()
        XCTAssertTrue(app.staticTexts["import.progress"].waitForNonExistence(timeout: 15))
        let usable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"),
                                               object: app.buttons["settings.import"])
        XCTAssertEqual(XCTWaiter().wait(for: [usable], timeout: 15), .completed)
    }

    /// Replace removes items whose screens are still open on other tabs' stacks.
    @MainActor
    func testReplacingWhileItemsAreOpenElsewhere() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestingInMemoryStore", "-seedSampleCatalog", "-uiTestingImportFixture"]
        app.launch()

        let books = app.buttons["home.section.books"]
        XCTAssertTrue(books.waitForExistence(timeout: 15))
        books.tap()
        openAll(in: app)
        let cell = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label BEGINSWITH %@", "grid.item.", "Dune")).firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 15))
        cell.tap()
        let title = app.staticTexts["detail.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 15))

        app.tabBars.buttons["Search"].tap()
        let field = app.searchFields["Search All Items"]
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        field.tap()
        field.typeText("Neuromancer")
        let found = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "search.result.")).firstMatch
        XCTAssertTrue(found.waitForExistence(timeout: 15))
        found.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 15))

        app.tabBars.buttons["Settings"].tap()
        _ = startImport(in: app)
        app.buttons["Replace Catalog"].firstMatch.tap()
        let result = app.alerts["Imported 3 items"]
        XCTAssertTrue(result.waitForExistence(timeout: 30))
        close(result, in: app)

        app.tabBars.buttons["Library"].tap()
        XCTAssertTrue(app.navigationBars["Content"].waitForExistence(timeout: 15))
        XCTAssertTrue(title.waitForNonExistence(timeout: 15))
        books.tap()
        openAll(in: app)
        let added = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label BEGINSWITH %@", "grid.item.", "Fixture Book")).firstMatch
        XCTAssertTrue(added.waitForExistence(timeout: 15))
        XCTAssertEqual(cellLabels(in: app).count, 1)

        app.tabBars.buttons["Search"].tap()
        XCTAssertTrue(app.navigationBars["Search"].waitForExistence(timeout: 15))
        XCTAssertTrue(title.waitForNonExistence(timeout: 15))
        XCTAssertEqual(app.state, .runningForeground)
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
        close(first, in: app)

        merge = startImport(in: app)
        merge.tap()
        let second = app.alerts["Imported 0 items"]
        XCTAssertTrue(second.waitForExistence(timeout: 30))
        XCTAssertTrue(second.staticTexts["3 duplicates skipped"].exists)
        close(second, in: app)

        app.tabBars.buttons["Library"].tap()
        XCTAssertTrue(app.navigationBars["Content"].waitForExistence(timeout: 15))
        for (id, section, title) in [("books", "Books", "Fixture Book"),
                                     ("movies", "Movies", "Fixture Movie"),
                                     ("videogames", "Videogames", "Fixture Game")] {
            let tile = app.buttons["home.section.\(id)"]
            XCTAssertTrue(tile.waitForExistence(timeout: 15))
            tile.tap()
            let bar = app.navigationBars[section]
            XCTAssertTrue(bar.waitForExistence(timeout: 15))
            openAll(in: app)
            let cell = app.buttons.matching(NSPredicate(
                format: "identifier BEGINSWITH %@ AND label BEGINSWITH %@", "grid.item.", title)).firstMatch
            XCTAssertTrue(cell.waitForExistence(timeout: 15), "\(title) missing in \(section)")
            XCTAssertEqual(cellLabels(in: app).count, 1)
            bar.buttons.element(boundBy: 0).tap()
            XCTAssertTrue(app.buttons["sectionhome.all"].waitForExistence(timeout: 15))
            bar.buttons.element(boundBy: 0).tap()
        }
    }
}
