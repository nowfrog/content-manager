import XCTest

final class EditorUITests: XCTestCase {
    @MainActor
    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        return app
    }

    @MainActor
    private func openSection(_ id: String, title: String, in app: XCUIApplication) {
        let tile = app.buttons["home.section.\(id)"]
        XCTAssertTrue(tile.waitForExistence(timeout: 15))
        tile.tap()
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 15))
        openAll(in: app)
    }

    @MainActor
    private func openEditor(_ title: String, in app: XCUIApplication) {
        let add = app.buttons["section.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 15))
        add.tap()
        let manual = app.buttons["add.manual"]
        XCTAssertTrue(manual.waitForExistence(timeout: 15))
        manual.tap()
        XCTAssertTrue(app.navigationBars["Add \(title)"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["editor.save"].waitForExistence(timeout: 15))
    }

    /// Scrolls the form until the element can be tapped.
    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication,
                        file: StaticString = #filePath, line: UInt = #line) {
        _ = element.waitForExistence(timeout: 5)
        for _ in 0..<6 where !(element.exists && element.isHittable) { app.swipeUp() }
        XCTAssertTrue(element.exists && element.isHittable, "\(element) not reachable", file: file, line: line)
    }

    /// Types into a field and presses Return, which closes the keyboard again.
    @MainActor
    private func type(_ text: String, into id: String, in app: XCUIApplication,
                      file: StaticString = #filePath, line: UInt = #line) {
        let field = app.textFields[id]
        reveal(field, in: app, file: file, line: line)
        field.tap()
        field.typeText(text + "\n")
    }

    @MainActor
    private func expectCell(_ prefix: String, in app: XCUIApplication,
                            file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            if cellLabels(in: app).contains(where: { $0.hasPrefix(prefix) }) { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        XCTFail("no cell \(prefix): \(cellLabels(in: app))", file: file, line: line)
    }

    @MainActor
    private func addBook(_ title: String, in app: XCUIApplication) {
        openSection("books", title: "Books", in: app)
        openEditor("Book", in: app)
        type(title, into: "editor.title", in: app)
        let save = app.buttons["editor.save"]
        XCTAssertTrue(save.isEnabled)
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 15))
        // The whole add sheet closes, not only the form.
        XCTAssertTrue(app.buttons["add.manual"].waitForNonExistence(timeout: 15), "the search stayed open")
    }

    @MainActor
    func testAddBookManuallyAppearsInGrid() {
        let app = launch(["-uiTestingInMemoryStore"])
        openSection("books", title: "Books", in: app)
        openEditor("Book", in: app)
        XCTAssertTrue(app.buttons["editor.cancel"].exists)
        let save = app.buttons["editor.save"]
        XCTAssertFalse(save.isEnabled)
        XCTAssertTrue(app.staticTexts["Title is required"].exists)

        type("The Left Hand of Darkness", into: "editor.title", in: app)
        XCTAssertTrue(app.staticTexts["Title is required"].waitForNonExistence(timeout: 15))
        type("1969", into: "editor.year", in: app)
        let addAuthor = app.buttons["editor.addAuthor"]
        reveal(addAuthor, in: app)
        addAuthor.tap()
        type("Ursula K. Le Guin", into: "editor.author.0", in: app)
        for _ in 0..<3 { app.swipeDown() }
        snapshot(app, named: "05-Editor-Book")
        app.swipeUp()
        snapshot(app, named: "05c-Editor-Book-Fields")

        XCTAssertTrue(save.isEnabled)
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 15))
        XCTAssertTrue(app.buttons["add.manual"].waitForNonExistence(timeout: 15), "the search stayed open")
        expectCell("The Left Hand of Darkness, Ursula K. Le Guin", in: app)
    }

    @MainActor
    func testSaveDisabledForBadYear() {
        let app = launch(["-uiTestingInMemoryStore", "-seedSampleCatalog"])
        openSection("videogames", title: "Videogames", in: app)
        openEditor("Videogame", in: app)
        type("Orbital Gardens", into: "editor.title", in: app)
        let save = app.buttons["editor.save"]
        XCTAssertTrue(save.isEnabled)

        type("abc", into: "editor.year", in: app)
        XCTAssertTrue(app.staticTexts["Enter a 4-digit year or TBA"].waitForExistence(timeout: 15))
        XCTAssertFalse(save.isEnabled)

        let year = app.textFields["editor.year"]
        year.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        year.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3) + "TBA\n")
        XCTAssertTrue(app.staticTexts["Enter a 4-digit year or TBA"].waitForNonExistence(timeout: 15))
        XCTAssertTrue(save.isEnabled)
        // The untouched status follows the year.
        let upcoming = app.buttons["editor.status.upcoming"]
        reveal(upcoming, in: app)
        XCTAssertTrue(upcoming.isSelected, "status is not Upcoming")
        XCTAssertFalse(app.buttons["editor.status.backlog"].isSelected)

        let suggestions = app.buttons["editor.platformSuggestions"]
        reveal(suggestions, in: app)
        suggestions.tap()
        let platform = app.buttons["PS5"]
        XCTAssertTrue(platform.waitForExistence(timeout: 15))
        platform.tap()
        XCTAssertEqual(app.textFields["editor.platform"].value as? String, "PS5")
        snapshot(app, named: "05b-Editor-Game")

        // Notes are kept in the data but not edited here. The form is lazy, so go to its end first.
        for _ in 0..<3 { app.swipeUp() }
        XCTAssertFalse(app.descendants(matching: .any)["editor.notes"].exists, "the editor has notes")
    }

    @MainActor
    func testSectionPlusOpensEditorAndCancels() {
        let app = launch(["-uiTestingInMemoryStore"])
        let tile = app.buttons["home.section.tvShows"]
        XCTAssertTrue(tile.waitForExistence(timeout: 15))
        tile.tap()
        XCTAssertTrue(app.navigationBars["TV Shows"].waitForExistence(timeout: 15))
        openEditor("TV Show", in: app)
        let cancel = app.buttons["editor.cancel"]
        XCTAssertTrue(cancel.exists)
        XCTAssertTrue(app.buttons["editor.save"].exists)
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 15))
        // Back on the search, to pick a result or add by hand again.
        XCTAssertTrue(app.buttons["add.manual"].waitForExistence(timeout: 15))
    }

    @MainActor
    func testItemSurvivesRelaunch() {
        let app = launch(["-uiTestingResetStore"])
        addBook("Kindred", in: app)
        expectCell("Kindred", in: app)
        app.terminate()

        let relaunched = launch([])
        openSection("books", title: "Books", in: relaunched)
        expectCell("Kindred", in: relaunched)
        XCTAssertEqual(cellSnapshots(in: relaunched).count, 1)
    }
}
