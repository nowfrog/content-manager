import XCTest

final class WatchingUITests: XCTestCase {
    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestingInMemoryStore", "-seedShowcase", "-uiTestingToday", "2026-12-31"]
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
    }
}
