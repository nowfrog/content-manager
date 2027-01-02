import XCTest

/// Adding starts from a section's +, with an online search before the form.
final class AddUITests: XCTestCase {
    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestingInMemoryStore", "-resetKeychainForUITests"]
        app.launch()
        return app
    }

    @MainActor
    private func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 15), "\(element) missing", file: file, line: line)
        element.tap()
    }

    @MainActor
    private func openSearch(_ id: String, singular: String, in app: XCUIApplication) {
        tap(app.buttons["home.section.\(id)"])
        tap(app.buttons["section.add"])
        XCTAssertTrue(app.navigationBars["Add \(singular)"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["add.manual"].waitForExistence(timeout: 15))
    }

    @MainActor
    func testPlusOpensSearchWithKeyboardAndMissingKeyMessage() {
        let app = launch()
        openSearch("movies", singular: "Movie", in: app)

        let field = app.textFields["add.query"]
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        let focused = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: field)
        XCTAssertEqual(XCTWaiter().wait(for: [focused], timeout: 10), .completed, "the keyboard is not open")
        XCTAssertFalse(app.buttons["add.scan"].exists, "movies offer an ISBN scan")

        field.typeText("Sample")
        XCTAssertTrue(app.staticTexts["Add your API key in Settings"].waitForExistence(timeout: 15))
        snapshot(app, named: "22-Add-Search")

        tap(app.buttons["add.manual"])
        XCTAssertTrue(app.navigationBars["Add Movie"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["editor.save"].waitForExistence(timeout: 15))
    }

    @MainActor
    func testBooksOfferISBNScan() {
        let app = launch()
        openSearch("books", singular: "Book", in: app)
        let scan = app.buttons["add.scan"]
        XCTAssertTrue(scan.waitForExistence(timeout: 15))
        // The simulator has no scanner.
        scan.tap()
        let alert = app.alerts["Scanning isn't available on this device."]
        XCTAssertTrue(alert.waitForExistence(timeout: 15))
        alert.buttons.firstMatch.tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 15))
        XCTAssertTrue(app.buttons["add.manual"].exists)
    }
}
