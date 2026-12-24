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
    }

    @MainActor
    private func cells(in app: XCUIApplication) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "grid.item."))
    }

    /// Frames and labels of the cells, read from one snapshot so a grid that is still
    /// updating (search, re-sort) cannot lose an element halfway through.
    @MainActor
    private func cellSnapshots(in app: XCUIApplication) -> [(frame: CGRect, label: String)] {
        var found: [(frame: CGRect, label: String)] = []
        var pending: [any XCUIElementSnapshot] = (try? app.snapshot()).map { [$0] } ?? []
        while let element = pending.popLast() {
            if element.elementType == .button && element.identifier.hasPrefix("grid.item.") {
                found.append((frame: element.frame, label: element.label))
            }
            pending.append(contentsOf: element.children)
        }
        return found
    }

    /// Labels of the visible cells in reading order (top to bottom, left to right).
    @MainActor
    private func cellLabels(in app: XCUIApplication) -> [String] {
        let ordered = cellSnapshots(in: app).sorted { a, b in
            if abs(a.frame.minY - b.frame.minY) > 1 { return a.frame.minY < b.frame.minY }
            return a.frame.minX < b.frame.minX
        }
        return ordered.map { $0.label }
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
    func testGridShowsSeededItemsAndSortChangesOrder() {
        let app = openSection("books", title: "Books", seed: true)
        XCTAssertTrue(cells(in: app).firstMatch.waitForExistence(timeout: 15))
        XCTAssertEqual(cells(in: app).count, 8)
        expectFirstCell("Dune", in: app)

        // Three columns of 2:3 covers.
        let frames = cellSnapshots(in: app).map { $0.frame }
        XCTAssertEqual(Set(frames.map { Int($0.minX.rounded()) }).count, 3, "columns: \(frames)")
        for frame in frames { XCTAssertEqual(frame.height / frame.width, 1.5, accuracy: 0.05) }

        for id in ["section.sort", "section.filter", "section.add"] {
            XCTAssertTrue(app.buttons[id].exists, "\(id) missing")
        }
        snapshot(app, named: "02-Section-Books")

        app.buttons["section.sort"].tap()
        let year = app.buttons["Year"]
        XCTAssertTrue(year.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Ascending"].exists)
        XCTAssertTrue(app.buttons["Descending"].exists)
        snapshot(app, named: "02c-Section-SortMenu")
        year.tap()
        expectFirstCell("Foundation", in: app)

        app.buttons["section.sort"].tap()
        let descending = app.buttons["Descending"]
        XCTAssertTrue(descending.waitForExistence(timeout: 15))
        descending.tap()
        expectFirstCell("The Winds of Winter", in: app)

        // The choice is remembered for this section.
        app.navigationBars["Books"].buttons.element(boundBy: 0).tap()
        tapTile("books", title: "Books", in: app)
        expectFirstCell("The Winds of Winter", in: app)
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
        XCTAssertTrue(app.navigationBars["Neuromancer"].waitForExistence(timeout: 15))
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
