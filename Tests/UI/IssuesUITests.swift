import XCTest

final class IssuesUITests: XCTestCase {
    private let older = "Fixture Older Issue"
    private let newer = "Fixture Newer Issue"

    @MainActor
    private func launchToSettings(_ extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestingInMemoryStore"] + extraArguments
        app.launch()
        let tab = app.tabBars.buttons["Settings"]
        XCTAssertTrue(tab.waitForExistence(timeout: 15))
        tab.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 15))
        return app
    }

    /// Waits for the Settings row to report this open count; the badge may be read as
    /// part of the row's label or as its value.
    @MainActor
    private func expectBadge(_ expected: String, on row: XCUIElement,
                             file: StaticString = #filePath, line: UInt = #line) {
        let shown = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", expected, expected),
            object: row)
        XCTAssertEqual(XCTWaiter().wait(for: [shown], timeout: 15), .completed,
                       "row was \(row.label) / \(String(describing: row.value)), expected \(expected)",
                       file: file, line: line)
    }

    @MainActor
    private func openIssues(in app: XCUIApplication) {
        app.buttons["settings.issues"].tap()
        XCTAssertTrue(app.navigationBars["Issues"].waitForExistence(timeout: 15))
    }

    @MainActor
    func testNoIssuesShowsNoneAndAnEmptyList() {
        let app = launchToSettings()
        let row = app.buttons["settings.issues"]
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        expectBadge("None", on: row)
        openIssues(in: app)
        XCTAssertTrue(app.staticTexts["No Issues"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["issues.clearAll"].exists)
    }

    @MainActor
    func testDismissingAndClearingIssues() {
        let app = launchToSettings(["-uiTestingSeedIssues"])
        let row = app.buttons["settings.issues"]
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        expectBadge("2", on: row)
        openIssues(in: app)

        let newerTitle = app.staticTexts[newer]
        let olderTitle = app.staticTexts[older]
        XCTAssertTrue(newerTitle.waitForExistence(timeout: 15))
        XCTAssertTrue(olderTitle.exists)
        XCTAssertLessThan(newerTitle.frame.minY, olderTitle.frame.minY, "newest issue is not first")
        XCTAssertTrue(app.staticTexts["Fixture detail of the newer issue"].exists)
        XCTAssertTrue(app.staticTexts["Fixture detail of the older issue"].exists)
        snapshot(app, named: "09-Issues")

        newerTitle.swipeLeft()
        let dismiss = app.buttons["Dismiss"].firstMatch
        XCTAssertTrue(dismiss.waitForExistence(timeout: 15))
        dismiss.tap()
        XCTAssertTrue(newerTitle.waitForNonExistence(timeout: 15))
        XCTAssertTrue(olderTitle.exists)

        app.navigationBars["Issues"].buttons.element(boundBy: 0).tap()
        expectBadge("1", on: row)
        openIssues(in: app)

        app.buttons["issues.clearAll"].tap()
        XCTAssertTrue(app.staticTexts["Dismiss all issues?"].waitForExistence(timeout: 15))
        app.buttons["Dismiss All"].firstMatch.tap()
        XCTAssertTrue(olderTitle.waitForNonExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["No Issues"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["issues.clearAll"].exists)

        app.navigationBars["Issues"].buttons.element(boundBy: 0).tap()
        expectBadge("None", on: row)
    }
}
