import XCTest

final class SectionUITests: XCTestCase {
    @MainActor
    private func openSection(_ id: String, title: String, seed: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestingInMemoryStore"] + (seed ? ["-seedSampleCatalog"] : [])
        app.launch()
        tapTile(id, title: title, in: app)
        return app
    }

    @MainActor
    private func tapTile(_ id: String, title: String, in app: XCUIApplication) {
        let tile = app.buttons["home.section.\(id)"]
        XCTAssertTrue(tile.waitForExistence(timeout: 15))
        tile.tap()
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 15))
        openAll(in: app)
    }

    @MainActor
    private func cells(in app: XCUIApplication) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "grid.item."))
    }

    @MainActor
    private func expectFirstCell(_ title: String, in app: XCUIApplication,
                                 file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            if cellLabels(in: app).first?.hasPrefix(title) == true { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        XCTFail("first cell is not \(title): \(cellLabels(in: app))", file: file, line: line)
    }

    @MainActor
    func testGridHasOnlyAddAndGroupsBooksByStatus() {
        let app = openSection("books", title: "Books", seed: true)
        XCTAssertTrue(cells(in: app).firstMatch.waitForExistence(timeout: 15))
        XCTAssertEqual(cells(in: app).count, 8)

        XCTAssertTrue(app.buttons["section.add"].exists)
        XCTAssertFalse(app.buttons["section.sort"].exists, "the sort menu is still there")
        XCTAssertFalse(app.buttons["section.filter"].exists, "the filter button is still there")

        let headers = ["Being Read", "Read", "Unread"].map {
            app.descendants(matching: .any)["grid.header.\($0)"].firstMatch
        }
        for header in headers {
            XCTAssertTrue(header.waitForExistence(timeout: 15), "header missing: \(header)")
        }
        XCTAssertFalse(app.descendants(matching: .any)["grid.header.Upcoming"].exists, "empty group shown")
        let ys = headers.map { $0.frame.minY }
        XCTAssertEqual(ys, ys.sorted(), "headers out of order: \(ys)")

        // Three columns of 2:3 covers.
        let snapshots = cellSnapshots(in: app)
        let frames = snapshots.map { $0.frame }
        XCTAssertEqual(Set(frames.map { Int($0.minX.rounded()) }).count, 3, "columns: \(frames)")
        for frame in frames { XCTAssertEqual(frame.height / frame.width, 1.5, accuracy: 0.05) }

        // A to Z within a group: the cells between the Read and the Unread headers.
        let read = snapshots
            .filter { $0.frame.minY >= headers[1].frame.maxY - 1 && $0.frame.maxY <= headers[2].frame.minY + 1 }
            .sorted { $0.frame.minX < $1.frame.minX }
            .map { $0.label }
        let expected = ["Dune", "Neuromancer", "The Name of the Rose"]
        XCTAssertEqual(read.count, expected.count, "under Read: \(read)")
        for (label, title) in zip(read, expected) {
            XCTAssertTrue(label.hasPrefix(title), "under Read: \(read)")
        }
        snapshot(app, named: "20-Books-All-Grouped")
    }

    @MainActor
    func testSectionSearchFiltersByTitle() {
        let app = openSection("books", title: "Books", seed: true)
        let field = app.searchFields["Search Books"]
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        field.tap()
        field.typeText("neuro")
        expectFirstCell("Neuromancer", in: app)
        XCTAssertEqual(cells(in: app).count, 1)

        cells(in: app).firstMatch.tap()
        let title = app.staticTexts["detail.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 15))
        XCTAssertEqual(title.label, "Neuromancer")
    }

    @MainActor
    func testEmptySectionShowsAddHint() {
        let app = openSection("books", title: "Books", seed: false)
        XCTAssertTrue(app.staticTexts["No Books Yet"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Tap + to add one."].exists)
        XCTAssertTrue(app.descendants(matching: .any)["section.empty"].firstMatch.exists)
        XCTAssertEqual(cells(in: app).count, 0)
        XCTAssertTrue(app.buttons["section.add"].exists)
        snapshot(app, named: "02b-Section-Empty")
    }
}
