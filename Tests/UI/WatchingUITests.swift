import XCTest

final class WatchingUITests: XCTestCase {
    /// Launches with an in-memory store on a fixed day; `seed` adds the showcase catalog.
    @MainActor
    private func launch(seed: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestingInMemoryStore", "-uiTestingToday", "2026-12-31"]
            + (seed ? ["-seedShowcase"] : [])
        app.launch()
        return app
    }

    @MainActor
    private func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 15), "\(element) missing", file: file, line: line)
        element.tap()
    }

    /// The row of the show whose title is `title`.
    @MainActor
    private func row(_ title: String, in app: XCUIApplication,
                     file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@",
                                                   "watching.row.", title)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15), "\(title) missing", file: file, line: line)
        return row
    }

    /// The ✓ button of a row; it carries the same show id.
    @MainActor
    private func check(of row: XCUIElement, in app: XCUIApplication) -> XCUIElement {
        app.buttons[row.identifier.replacingOccurrences(of: "watching.row.", with: "watching.check.")]
    }

    /// The + of the screen opens the search, whose Add manually opens a new TV show already marked Watching.
    @MainActor
    private func expectAddOpensAWatchingShow(in app: XCUIApplication,
                                             file: StaticString = #filePath, line: UInt = #line) {
        let add = app.buttons["section.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 15), "+ missing", file: file, line: line)
        XCTAssertEqual(add.label, "Add to TV Shows", file: file, line: line)
        add.tap()
        let manual = app.buttons["add.manual"]
        XCTAssertTrue(manual.waitForExistence(timeout: 15), "no search step", file: file, line: line)
        manual.tap()
        XCTAssertTrue(app.navigationBars["Add TV Show"].waitForExistence(timeout: 15), "no editor",
                      file: file, line: line)
        let watching = app.buttons["editor.status.watching"]
        // The form is lazy, and the status rows start below the fold.
        for _ in 0..<4 where !watching.exists { app.swipeUp() }
        XCTAssertTrue(watching.waitForExistence(timeout: 15), file: file, line: line)
        XCTAssertTrue(watching.isSelected, "status is not Watching", file: file, line: line)
    }

    @MainActor
    func testAddFromAnEmptyWatching() {
        let app = launch(seed: false)
        tap(app.buttons["home.section.tvShows"])
        tap(app.buttons["sectionhome.status.watching"])
        XCTAssertTrue(app.staticTexts["No Items"].waitForExistence(timeout: 15))
        expectAddOpensAWatchingShow(in: app)
    }

    @MainActor
    func testWatchingGroupsAndTicks() {
        let app = launch()
        tap(app.buttons["home.section.tvShows"])
        tap(app.buttons["sectionhome.status.watching"])
        XCTAssertTrue(app.navigationBars["Watching"].waitForExistence(timeout: 15))

        let upToDate = app.staticTexts["UP TO DATE"]
        let toWatch = app.staticTexts["TO WATCH"]
        XCTAssertTrue(upToDate.waitForExistence(timeout: 15))
        XCTAssertTrue(toWatch.waitForExistence(timeout: 15))
        XCTAssertLessThan(upToDate.frame.minY, toWatch.frame.minY)

        let caughtUp = row("Caught Up Show", in: app)
        XCTAssertTrue(caughtUp.label.contains("S02E01 · TBA"), caughtUp.label)
        XCTAssertGreaterThan(caughtUp.frame.minY, upToDate.frame.minY)
        XCTAssertLessThan(caughtUp.frame.minY, toWatch.frame.minY)
        XCTAssertFalse(check(of: caughtUp, in: app).exists)

        let sample = row("Sample Show", in: app)
        XCTAssertTrue(sample.label.contains("S01E07 · +3 left"), sample.label)
        XCTAssertGreaterThan(sample.frame.minY, toWatch.frame.minY)

        let unlinked = row("Unlinked Show", in: app)
        XCTAssertTrue(unlinked.label.contains("Not linked"), unlinked.label)
        XCTAssertGreaterThan(unlinked.frame.minY, sample.frame.minY)
        XCTAssertFalse(check(of: unlinked, in: app).exists)

        XCTAssertEqual(check(of: sample, in: app).label, "Mark Sample Show S01E07 watched")
        tap(check(of: sample, in: app))
        let ticked = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS %@", "S01E08 · +2 left"), object: sample)
        XCTAssertEqual(XCTWaiter().wait(for: [ticked], timeout: 15), .completed, sample.label)
        // The ✓ does not open the show.
        XCTAssertTrue(app.navigationBars["Watching"].exists)
        XCTAssertFalse(app.staticTexts["detail.title"].exists)
        snapshot(app, named: "16-Watching")

        sample.tap()
        let title = app.staticTexts["detail.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 15))
        XCTAssertEqual(title.label, "Sample Show")

        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Watching"].waitForExistence(timeout: 15))
        expectAddOpensAWatchingShow(in: app)
    }
}
