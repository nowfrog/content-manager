import XCTest

final class SectionHomeUITests: XCTestCase {
    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestingInMemoryStore", "-seedSampleCatalog"]
        app.launch()
        return app
    }

    @MainActor
    private func tap(_ id: String, in app: XCUIApplication,
                     file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[id].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 15), "\(id) missing", file: file, line: line)
        button.tap()
    }

    /// Waits for a row of the section page to show `count`.
    @MainActor
    private func expectCount(_ count: Int, _ row: String, in app: XCUIApplication,
                             file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons["sectionhome.\(row)"]
        XCTAssertTrue(button.waitForExistence(timeout: 15), "\(row) missing", file: file, line: line)
        let shown = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "\(count)"),
                                              object: button)
        XCTAssertEqual(XCTWaiter().wait(for: [shown], timeout: 15), .completed,
                       "\(row) shows \(String(describing: button.value))", file: file, line: line)
    }

    @MainActor
    private func expectCells(_ titles: [String], in app: XCUIApplication,
                             file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            let labels = cellLabels(in: app)
            if labels.count == titles.count, zip(labels, titles).allSatisfy({ $0.hasPrefix($1) }) { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        XCTFail("expected \(titles): \(cellLabels(in: app))", file: file, line: line)
    }

    @MainActor
    private func goBack(in app: XCUIApplication) {
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
    }

    @MainActor
    func testSectionPageListsAllAndStatusesAndOpensTheirGrids() {
        let app = launch()
        tap("home.section.videogames", in: app)
        XCTAssertTrue(app.navigationBars["Videogames"].waitForExistence(timeout: 15))
        let rows = [("all", "All", 10), ("status.upcoming", "Upcoming", 3), ("status.backlog", "Backlog", 3),
                    ("status.playing", "Playing", 2), ("status.played", "Played", 2)]
        for (id, title, count) in rows {
            expectCount(count, id, in: app)
            XCTAssertEqual(app.buttons["sectionhome.\(id)"].label, title)
        }
        let ys = rows.map { app.buttons["sectionhome.\($0.0)"].frame.minY }
        XCTAssertEqual(ys, ys.sorted(), "rows out of order")
        XCTAssertTrue(app.buttons["section.add"].exists)

        tap("sectionhome.status.backlog", in: app)
        XCTAssertTrue(app.navigationBars["Backlog"].waitForExistence(timeout: 15))
        expectCells(["Chrono Trigger", "Persona 5 Royal", "Starfield"], in: app)

        goBack(in: app)
        XCTAssertTrue(app.navigationBars["Videogames"].waitForExistence(timeout: 15))
        goBack(in: app)
        tap("home.section.books", in: app)
        expectCount(8, "all", in: app)
        snapshot(app, named: "11-Section-Home-Books")
    }

    @MainActor
    func testItemThatLeavesTheStatusKeepsItsScreenAndLeavesTheGrid() {
        let app = launch()
        tap("home.section.movies", in: app)
        expectCount(5, "status.watched", in: app)
        tap("sectionhome.status.watched", in: app)
        expectCells(["Akira", "Alien", "Blade Runner", "Heat", "Spirited Away"], in: app)

        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label BEGINSWITH %@",
                                         "grid.item.", "Heat")).firstMatch.tap()
        let title = app.staticTexts["detail.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 15))
        tap("detail.status.didntWatch", in: app)
        XCTAssertTrue(app.buttons["detail.status.didntWatch"].wait(for: \.isSelected, toEqual: true, timeout: 15))
        // The item left the scope, but its screen stays.
        XCTAssertEqual(title.label, "Heat")

        goBack(in: app)
        expectCells(["Akira", "Alien", "Blade Runner", "Spirited Away"], in: app)
        goBack(in: app)
        expectCount(4, "status.watched", in: app)
        expectCount(4, "status.didntWatch", in: app)
    }
}
