import XCTest

final class FilterUITests: XCTestCase {
    @MainActor
    private func openSection(_ id: String, title: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestingInMemoryStore", "-seedSampleCatalog"]
        app.launch()
        let tile = app.buttons["home.section.\(id)"]
        XCTAssertTrue(tile.waitForExistence(timeout: 15))
        tile.tap()
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 15))
        openAll(in: app)
        return app
    }

    @MainActor
    private func tap(_ id: String, in app: XCUIApplication,
                     file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[id]
        XCTAssertTrue(button.waitForExistence(timeout: 15), "\(id) missing", file: file, line: line)
        button.tap()
    }

    /// The count shown on a value row of the filter sheet.
    @MainActor
    private func count(_ id: String, in app: XCUIApplication,
                       file: StaticString = #filePath, line: UInt = #line) -> String? {
        let row = app.buttons[id]
        XCTAssertTrue(row.waitForExistence(timeout: 15), "\(id) missing", file: file, line: line)
        return row.value as? String
    }

    @MainActor
    private func expectCells(_ expected: Int, in app: XCUIApplication,
                             file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            if cellSnapshots(in: app).count == expected { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        XCTFail("expected \(expected) cells: \(cellLabels(in: app))", file: file, line: line)
    }

    @MainActor
    private func expectSheetClosed(in app: XCUIApplication,
                                   file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.buttons["filter.done"].waitForNonExistence(timeout: 15),
                      "filter sheet still open", file: file, line: line)
    }

    @MainActor
    func testFilterByStatusShowsOnlyMatchingItems() {
        let app = openSection("books", title: "Books")
        expectCells(8, in: app)

        tap("section.filter", in: app)
        XCTAssertTrue(app.navigationBars["Filters"].waitForExistence(timeout: 15))
        for dimension in ["status", "year", "authors", "series", "volume", "language"] {
            XCTAssertTrue(app.buttons["filter.dimension.\(dimension)"].exists, "\(dimension) missing")
        }
        snapshot(app, named: "04-Filters")

        tap("filter.dimension.status", in: app)
        XCTAssertEqual(count("filter.value.status.Unread", in: app), "3")
        snapshot(app, named: "04d-Filter-Status")
        XCTAssertEqual(count("filter.value.status.Being Read", in: app), "2")
        XCTAssertEqual(count("filter.value.status.Read", in: app), "3")
        tap("filter.value.status.Read", in: app)

        expectSheetClosed(in: app)
        expectCells(3, in: app)
        XCTAssertEqual(cellLabels(in: app).map { $0.hasPrefix("Dune") }, [true, false, false],
                       "filtered grid keeps the title order")
        XCTAssertTrue(app.buttons["filter.active.status"].exists)
        // The capsule shows the status's color.
        snapshot(app, named: "04e-Filter-Active-Status")

        // Counts of another dimension follow the active filter.
        tap("section.filter", in: app)
        tap("filter.dimension.language", in: app)
        XCTAssertEqual(count("filter.value.language.English", in: app), "2")
        XCTAssertEqual(count("filter.value.language.Italian", in: app), "1")
        tap("filter.value.language.English", in: app)
        expectSheetClosed(in: app)
        expectCells(2, in: app)
        XCTAssertTrue(app.buttons["filter.active.language"].exists)

        // Filters combine with the title search.
        let field = app.searchFields["Search Books"]
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        field.tap()
        field.typeText("neuro")
        expectCells(1, in: app)
    }

    @MainActor
    func testRemovingActiveFilterRestoresGrid() {
        let app = openSection("mangas", title: "Mangas")
        expectCells(9, in: app)

        // The sheet can be closed without picking anything, also from a value list.
        tap("section.filter", in: app)
        tap("filter.done", in: app)
        expectSheetClosed(in: app)
        tap("section.filter", in: app)
        tap("filter.dimension.authors", in: app)
        XCTAssertTrue(app.navigationBars["Authors"].waitForExistence(timeout: 15))
        tap("filter.done", in: app)
        expectSheetClosed(in: app)
        expectCells(9, in: app)

        tap("section.filter", in: app)
        tap("filter.dimension.authors", in: app)
        XCTAssertEqual(count("filter.value.authors.Akira Toriyama", in: app), "3")
        snapshot(app, named: "04b-Filter-Authors")

        let field = app.searchFields["Search Authors"]
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        field.tap()
        field.typeText("toriy")
        XCTAssertTrue(app.buttons["filter.value.authors.Kentaro Miura"].waitForNonExistence(timeout: 15))
        tap("filter.value.authors.Akira Toriyama", in: app)

        expectSheetClosed(in: app)
        expectCells(3, in: app)
        let chip = app.buttons["filter.active.authors"]
        XCTAssertTrue(chip.waitForExistence(timeout: 15))
        snapshot(app, named: "04c-Filter-Active")

        chip.tap()
        expectCells(9, in: app)
        XCTAssertTrue(chip.waitForNonExistence(timeout: 15))
    }
}
