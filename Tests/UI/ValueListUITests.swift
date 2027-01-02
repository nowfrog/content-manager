import XCTest

final class ValueListUITests: XCTestCase {
    @MainActor
    private func openDirectors() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestingInMemoryStore", "-seedShowcase"]
        app.launch()
        tap("home.section.movies", in: app)
        tap("sectionhome.filter.directors", in: app)
        XCTAssertTrue(app.navigationBars["Directors"].waitForExistence(timeout: 15))
        return app
    }

    @MainActor
    private func tap(_ id: String, in app: XCUIApplication,
                     file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[id].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 15), "\(id) missing", file: file, line: line)
        button.tap()
    }

    /// The rows of the list with this value. In Edit mode the system puts "Remove" before the
    /// label of a row that can be deleted.
    @MainActor
    private func rows(_ value: String, in app: XCUIApplication) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label IN %@",
                                         "filtervalue.", [value, "Remove, \(value)"]))
    }

    @MainActor
    func testRenameMergesDirectors() {
        let app = openDirectors()
        tap("filtervalues.edit", in: app)
        let sample = rows("Sample Director", in: app).firstMatch
        XCTAssertTrue(sample.waitForExistence(timeout: 15))
        sample.tap()
        XCTAssertTrue(app.navigationBars["Edit Director"].waitForExistence(timeout: 15), "no sheet")

        let field = app.textFields["valueeditor.name"]
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        // At the trailing edge, so that the cursor lands after the name.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        let old = field.value as? String ?? ""
        XCTAssertEqual(old, "Sample Director")
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count))
        XCTAssertFalse(app.buttons["valueeditor.save"].isEnabled, "a blank name can be saved")
        field.typeText("Example Director")
        tap("valueeditor.save", in: app)
        XCTAssertTrue(app.navigationBars["Edit Director"].waitForNonExistence(timeout: 15))
        tap("filtervalues.done", in: app)

        XCTAssertTrue(app.buttons["filtervalues.edit"].waitForExistence(timeout: 15))
        XCTAssertTrue(rows("Sample Director", in: app).firstMatch.waitForNonExistence(timeout: 15))
        XCTAssertEqual(rows("Example Director", in: app).count, 1)
        XCTAssertEqual(rows("Example Director", in: app).firstMatch.value as? String, "2")
    }

    @MainActor
    func testDeleteAndUnassigned() {
        let app = openDirectors()
        tap("filtervalues.edit", in: app)
        let unassigned = app.buttons["filtervalue.unassigned"]
        XCTAssertTrue(unassigned.waitForExistence(timeout: 15))
        let sample = rows("Sample Director", in: app).firstMatch
        XCTAssertTrue(sample.waitForExistence(timeout: 15))
        XCTAssertLessThan(unassigned.frame.minY, rows("Example Director", in: app).firstMatch.frame.minY)
        snapshot(app, named: "21-Value-List-Edit")

        // The system's red minus has no stable name: it is at the leading edge of the row.
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 30, dy: sample.frame.midY))
            .tap()
        tap("Delete", in: app)
        XCTAssertTrue(sample.waitForNonExistence(timeout: 15), "not deleted")

        // The setting outlives the app, so a repeated run can find it on already.
        setShowsUnassigned(true, in: app)
        XCTAssertEqual(unassigned.value as? String, "Show")
        tap("filtervalues.done", in: app)
        XCTAssertTrue(app.buttons["filtervalues.edit"].waitForExistence(timeout: 15))
        XCTAssertTrue(unassigned.waitForExistence(timeout: 15), "Unassigned not listed")
        XCTAssertEqual(unassigned.label, "Unassigned")
        // The movie keeps its director; the four shows have none now.
        XCTAssertEqual(unassigned.value as? String, "4")
        XCTAssertLessThan(unassigned.frame.minY, rows("Example Director", in: app).firstMatch.frame.minY)

        // Back to Hide, which also leaves the setting as it was found.
        tap("filtervalues.edit", in: app)
        setShowsUnassigned(false, in: app)
        XCTAssertEqual(unassigned.value as? String, "Hide")
        tap("filtervalues.done", in: app)
        XCTAssertTrue(unassigned.waitForNonExistence(timeout: 15), "Unassigned still listed")
    }

    /// From Edit mode, opens the Unassigned row, sets its switch and comes back.
    @MainActor
    private func setShowsUnassigned(_ shows: Bool, in app: XCUIApplication,
                                    file: StaticString = #filePath, line: UInt = #line) {
        tap("filtervalue.unassigned", in: app, file: file, line: line)
        let toggle = app.switches["unassigned.show"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 15), "no switch", file: file, line: line)
        let wanted = shows ? "1" : "0"
        if toggle.value as? String != wanted {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        }
        let set = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", wanted), object: toggle)
        XCTAssertEqual(XCTWaiter().wait(for: [set], timeout: 15), .completed, "switch", file: file, line: line)
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(toggle.waitForNonExistence(timeout: 15), file: file, line: line)
    }
}
