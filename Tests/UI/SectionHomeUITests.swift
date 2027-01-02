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
        let gameFilters = [(id: "platform", title: "Platform"), (id: "region", title: "Region"),
                           (id: "year", title: "Release Date")]
        for filter in gameFilters {
            let row = app.buttons["sectionhome.filter.\(filter.id)"]
            XCTAssertTrue(row.waitForExistence(timeout: 15), "\(filter.id) missing")
            XCTAssertEqual(row.label, filter.title)
        }
        let gameFilterYs = gameFilters.map { app.buttons["sectionhome.filter.\($0.id)"].frame.minY }
        XCTAssertEqual(gameFilterYs, gameFilterYs.sorted(), "game filters out of order")
        snapshot(app, named: "12b-Section-Home-Games")

        tap("sectionhome.status.backlog", in: app)
        XCTAssertTrue(app.navigationBars["Backlog"].waitForExistence(timeout: 15))
        expectCells(["Fixture Quest", "Persona 5 Royal", "Starfield"], in: app)

        goBack(in: app)
        XCTAssertTrue(app.navigationBars["Videogames"].waitForExistence(timeout: 15))
        goBack(in: app)
        tap("home.section.books", in: app)
        expectCount(8, "all", in: app)
        XCTAssertTrue(app.staticTexts["Filters"].exists, "no Filters header")
        let filters = [(id: "series", title: "Series"), (id: "authors", title: "Author"),
                       (id: "language", title: "Language"), (id: "year", title: "Date Published")]
        for filter in filters {
            let row = app.buttons["sectionhome.filter.\(filter.id)"]
            XCTAssertTrue(row.waitForExistence(timeout: 15), "\(filter.id) missing")
            XCTAssertEqual(row.label, filter.title)
        }
        let filterYs = filters.map { app.buttons["sectionhome.filter.\($0.id)"].frame.minY }
        XCTAssertEqual(filterYs, filterYs.sorted(), "filters out of order")
        snapshot(app, named: "11-Section-Home-Books")

        goBack(in: app)
        tap("home.section.movies", in: app)
        let movieRows = ["upcoming", "didntWatch", "watching", "watched"]
        expectCount(0, "status.watching", in: app)
        for id in movieRows {
            XCTAssertTrue(app.buttons["sectionhome.status.\(id)"].exists, "\(id) missing")
        }
        let movieYs = movieRows.map { app.buttons["sectionhome.status.\($0)"].frame.minY }
        XCTAssertEqual(movieYs, movieYs.sorted(), "movie rows out of order")
    }

    @MainActor
    func testAddingFromAStatusGridPreselectsThatStatus() {
        let app = launch()
        tap("home.section.videogames", in: app)
        tap("sectionhome.status.playing", in: app)
        XCTAssertTrue(app.navigationBars["Playing"].waitForExistence(timeout: 15))
        tap("section.add", in: app)
        tap("add.manual", in: app)
        let playing = app.buttons["editor.status.playing"]
        // The form is lazy, and the status rows start below the fold.
        for _ in 0..<4 where !playing.exists { app.swipeUp() }
        XCTAssertTrue(playing.waitForExistence(timeout: 15))
        XCTAssertTrue(playing.isSelected, "status is not Playing")
        XCTAssertFalse(app.buttons["editor.status.backlog"].isSelected)
    }

    @MainActor
    func testReleaseDateShowsMoviesAndShowsWhileAllStaysSingleSection() {
        let app = launch()
        let both = ["Dune: Part Three", "Paper Lantern Harbor"]

        tap("home.section.movies", in: app)
        tap("sectionhome.filter.year", in: app)
        XCTAssertTrue(app.navigationBars["Release Date"].waitForExistence(timeout: 15))
        openYear("2026", count: 2, in: app, screenshot: "13-Filter-Values")
        expectCells(both, in: app)

        goBack(in: app)
        goBack(in: app)
        XCTAssertTrue(app.navigationBars["Movies"].waitForExistence(timeout: 15))
        snapshot(app, named: "12-Section-Home-Movies")
        openAll(in: app)
        expectCells(["Akira", "Alien", "Avengers: Secret Wars", "Blade Runner", "Dune: Part Three", "Heat",
                     "Home Video Compilation", "Spirited Away"], in: app)

        goBack(in: app)
        goBack(in: app)
        tap("home.section.tvShows", in: app)
        tap("sectionhome.filter.year", in: app)
        openYear("2026", count: 2, in: app)
        expectCells(both, in: app)
    }

    /// Picks a year in a filter's list of values.
    @MainActor
    private func openYear(_ year: String, count: Int, in app: XCUIApplication, screenshot: String? = nil,
                          file: StaticString = #filePath, line: UInt = #line) {
        let value = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label == %@",
                                                     "filtervalue.", year)).firstMatch
        XCTAssertTrue(value.waitForExistence(timeout: 15), "\(year) missing", file: file, line: line)
        XCTAssertEqual(value.value as? String, "\(count)", file: file, line: line)
        if let screenshot { snapshot(app, named: screenshot) }
        value.tap()
        XCTAssertTrue(app.navigationBars[year].waitForExistence(timeout: 15), "no grid", file: file, line: line)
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
