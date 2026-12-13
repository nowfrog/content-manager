import XCTest

final class HomeUITests: XCTestCase {
    private let ids = ["books", "comics", "mangas", "movies", "tvShows", "videogames"]
    private let labels = ["Books", "Comics", "Mangas", "Movies", "TV Shows", "Videogames"]

    /// Launches with an in-memory store so counts are deterministic; `seed` adds the sample catalog.
    @MainActor
    private func launch(seed: Bool = false, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestingInMemoryStore"] + (seed ? ["-seedSampleCatalog"] : []) + extra
        app.launch()
        return app
    }

    @MainActor
    private func count(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["home.count.\(id)"].firstMatch
    }

    @MainActor
    private func expectLabel(_ element: XCUIElement, _ expected: String, _ what: String) {
        XCTAssertTrue(element.waitForExistence(timeout: 15), "\(what) not found")
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", expected), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 15), .completed,
                       "\(what) was \(element.label), expected \(expected)")
    }

    @MainActor
    func testHomeShowsSixSectionsInOrder() {
        let app = launch()
        for (id, label) in zip(ids, labels) {
            let cell = app.buttons["home.section.\(id)"]
            XCTAssertTrue(cell.waitForExistence(timeout: 15))
            XCTAssertTrue(cell.label.contains(label))
        }
        // order: each row is below the previous one
        let ys = ids.map { app.buttons["home.section.\($0)"].frame.minY }
        XCTAssertEqual(ys, ys.sorted())
        XCTAssertTrue(app.navigationBars["Content Manager"].exists)
    }

    @MainActor
    func testHomeShowsCountsFromSeed() {
        let app = launch(seed: true)
        let expected = ["books": "8", "comics": "7", "mangas": "9", "movies": "8", "tvShows": "8", "videogames": "10"]
        for id in ids {
            expectLabel(count(id, in: app), expected[id]!, "home.count.\(id)")
        }
        XCTAssertTrue(app.staticTexts["LIBRARY"].exists || app.staticTexts["Library"].exists)
        XCTAssertTrue(app.searchFields["Search All Items"].exists)
        snapshot(app, named: "01-Home")
    }

    @MainActor
    func testGlobalSearchFindsItemInAnySection() {
        let app = launch(seed: true)
        let field = app.searchFields["Search All Items"]
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        field.tap()
        field.typeText("chrono trigger")
        let result = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "search.result.", "Chrono Trigger")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Videogames"].exists || app.staticTexts["VIDEOGAMES"].exists)
        snapshot(app, named: "01b-Home-Search")

        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "chrono trigger".count) + "zzzz")
        let noResults = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "No Results")).firstMatch
        XCTAssertTrue(noResults.waitForExistence(timeout: 15))
    }

    @MainActor
    func testHomeIsEnglishOnItalianDevice() {
        let app = launch(extra: ["-AppleLanguages", "(it)", "-AppleLocale", "it_IT"])
        for (id, label) in zip(ids, labels) {
            let cell = app.buttons["home.section.\(id)"]
            XCTAssertTrue(cell.waitForExistence(timeout: 15))
            XCTAssertTrue(cell.label.contains(label))
        }
        let settings = app.buttons["home.settings"]
        XCTAssertTrue(settings.exists)
        XCTAssertTrue(settings.label.contains("Settings"))
    }

    @MainActor
    func testOpeningASectionShowsItsEmptyState() {
        let app = launch()
        expectLabel(count("tvShows", in: app), "0", "home.count.tvShows")
        app.buttons["home.section.tvShows"].tap()
        XCTAssertTrue(app.navigationBars["TV Shows"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.otherElements["section.placeholder"].exists || app.staticTexts["No items yet"].exists)
        snapshot(app, named: "02-Section-TVShows")
    }
}
