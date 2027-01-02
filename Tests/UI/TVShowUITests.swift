import XCTest

final class TVShowUITests: XCTestCase {
    /// Launches the showcase catalog and opens a show from the Search tab.
    @MainActor
    private func openShow(_ title: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestingInMemoryStore", "-seedShowcase", "-uiTestingToday", "2026-12-31"]
        app.launch()
        tap(app.tabBars.buttons["Search"])
        let field = app.searchFields["Search All Items"]
        tap(field)
        field.typeText("\(title)\n")
        tap(app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "search.result.", title)).firstMatch)
        XCTAssertTrue(app.staticTexts["detail.title"].waitForExistence(timeout: 15), "no detail screen")
        return app
    }

    @MainActor
    private func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 15), "\(element) missing", file: file, line: line)
        element.tap()
    }

    /// Scrolls until the element is clear of the tab bar, then taps it.
    @MainActor
    private func scrollAndTap(_ element: XCUIElement, in app: XCUIApplication,
                              file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 15), "\(element) missing", file: file, line: line)
        func isClear() -> Bool {
            element.isHittable && element.frame.maxY < app.tabBars.firstMatch.frame.minY
        }
        for _ in 0..<8 where !isClear() { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(isClear(), "\(element) not reachable", file: file, line: line)
        element.tap()
    }

    @MainActor
    func testShowDetailHasInfoNextAndSeasons() {
        let app = openShow("Sample Show")
        XCTAssertEqual(app.staticTexts["detail.tv.info"].label, "2025 · 50 min · Running · Example Network")
        XCTAssertEqual(app.staticTexts["detail.tv.next"].label, "Next: S02E01 · in 76 days")
        XCTAssertFalse(app.buttons["detail.tv.link"].exists, "a linked show offers to link")

        let season = app.buttons["detail.season.1"]
        XCTAssertTrue(season.waitForExistence(timeout: 15), "no season")
        XCTAssertEqual(season.label, "Season 1 (6/10)")
        XCTAssertTrue(app.buttons["detail.season.1.check"].exists, "no season check")

        scrollAndTap(season, in: app)
        scrollAndTap(app.buttons["detail.episode.S01E07.check"], in: app)
        XCTAssertTrue(season.wait(for: \.label, toEqual: "Season 1 (7/10)", timeout: 15),
                      "wrong season label: \(season.label)")
        snapshot(app, named: "15-TV-Show")
    }

    @MainActor
    func testDidntWatchCanUnmarkTheEpisodes() {
        let app = openShow("Sample Show")
        let season = app.buttons["detail.season.1"]
        XCTAssertTrue(season.waitForExistence(timeout: 15), "no season")
        XCTAssertEqual(season.label, "Season 1 (6/10)")

        tap(app.buttons["detail.status.didntWatch"])
        tap(app.buttons["Unmark Episodes"])
        XCTAssertTrue(season.wait(for: \.label, toEqual: "Season 1 (0/10)", timeout: 15),
                      "wrong season label: \(season.label)")
    }

    @MainActor
    func testEditorAsksAboutTheTicksAndKeepsThem() {
        let app = openShow("Sample Show")
        tap(app.buttons["detail.edit"])
        XCTAssertTrue(app.navigationBars["Edit"].waitForExistence(timeout: 15), "no editor")
        scrollAndTap(app.buttons["editor.status.didntWatch"], in: app)
        tap(app.buttons["editor.save"])
        tap(app.buttons["Keep Episodes"])

        XCTAssertTrue(app.buttons["editor.save"].waitForNonExistence(timeout: 15), "the editor stayed open")
        XCTAssertTrue(app.buttons["detail.status.didntWatch"].wait(for: \.isSelected, toEqual: true, timeout: 15))
        XCTAssertEqual(app.buttons["detail.season.1"].label, "Season 1 (6/10)")
    }

    @MainActor
    func testUnlinkedShowOffersLinkAndSaysOffline() {
        let app = openShow("Unlinked Show")
        tap(app.buttons["detail.tv.link"])
        XCTAssertTrue(app.navigationBars["Link to TVmaze"].waitForExistence(timeout: 15), "no sheet")
        XCTAssertTrue(app.staticTexts["You're offline"].waitForExistence(timeout: 15), "no offline message")
    }
}
