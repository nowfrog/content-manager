import XCTest

final class ReleaseUITests: XCTestCase {
    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestingInMemoryStore", "-seedSampleCatalog", "-seedShowcase",
                               "-uiTestingToday", "2026-12-31"]
        app.launch()
        return app
    }

    @MainActor
    private func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 15), "\(element) missing", file: file, line: line)
        element.tap()
    }

    /// Scrolls the screen until the element can be tapped.
    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication,
                        file: StaticString = #filePath, line: UInt = #line) {
        _ = element.waitForExistence(timeout: 5)
        for _ in 0..<6 where !(element.exists && element.isHittable) { app.swipeUp() }
        XCTAssertTrue(element.exists && element.isHittable, "\(element) not reachable", file: file, line: line)
    }

    @MainActor
    func testUpcomingShowsTheFullReleaseDate() {
        let app = launch()
        tap(app.tabBars.buttons["Search"])
        let field = app.searchFields["Search All Items"]
        tap(field)
        field.typeText("Example Movie\n")
        tap(app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "search.result.", "Example Movie")).firstMatch)

        let row = app.descendants(matching: .any).matching(identifier: "detail.field.releaseDate")
        XCTAssertTrue(row.firstMatch.waitForExistence(timeout: 15), "no release date row")
        let dated = row.matching(NSPredicate(format: "label CONTAINS %@", "18 Dec 2027 · in 352 days")).firstMatch
        XCTAssertTrue(dated.exists, "wrong release date: \(row.allElementsBoundByIndex.map(\.label))")
        reveal(dated, in: app)
        snapshot(app, named: "17-Upcoming-Detail")
    }

    @MainActor
    func testReleaseDateOnlyForUpcoming() {
        let app = launch()
        tap(app.buttons["home.section.movies"])
        tap(app.buttons["section.add"])
        tap(app.buttons["add.manual"])
        XCTAssertTrue(app.navigationBars["Add Movie"].waitForExistence(timeout: 15))

        let upcoming = app.buttons["editor.status.upcoming"]
        reveal(upcoming, in: app)
        upcoming.tap()
        let add = app.buttons["editor.releaseDate.add"]
        reveal(add, in: app)
        add.tap()
        let picker = app.descendants(matching: .any)["editor.releaseDate"].firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 15), "no date picker")
        let remove = app.buttons["editor.releaseDate.remove"]
        reveal(remove, in: app)
        snapshot(app, named: "17b-Editor-ReleaseDate")
        remove.tap()
        XCTAssertTrue(add.waitForExistence(timeout: 15))

        let didntWatch = app.buttons["editor.status.didntWatch"]
        for _ in 0..<4 where !(didntWatch.exists && didntWatch.isHittable) { app.swipeDown() }
        tap(didntWatch)
        XCTAssertTrue(add.waitForNonExistence(timeout: 15), "release date shown for Didn't Watch")
        app.swipeUp()
        XCTAssertFalse(add.exists)
    }
}
