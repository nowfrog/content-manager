import XCTest

final class HomeUITests: XCTestCase {
    @MainActor
    func testHomeShowsSixSectionsInOrder() {
        let app = XCUIApplication(); app.launch()
        let ids = ["books", "comics", "mangas", "movies", "tvShows", "videogames"]
        let labels = ["Books", "Comics", "Mangas", "Movies", "TV Shows", "Videogames"]
        for (id, label) in zip(ids, labels) {
            let cell = app.buttons["home.section.\(id)"]
            XCTAssertTrue(cell.waitForExistence(timeout: 5))
            XCTAssertTrue(cell.label.contains(label))
        }
        // order: each row is below the previous one
        let ys = ids.map { app.buttons["home.section.\($0)"].frame.minY }
        XCTAssertEqual(ys, ys.sorted())
        XCTAssertTrue(app.navigationBars["Content Manager"].exists)
        snapshot(app, named: "01-Home")
    }

    @MainActor
    func testHomeIsEnglishOnItalianDevice() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(it)", "-AppleLocale", "it_IT"]
        app.launch()
        let ids = ["books", "comics", "mangas", "movies", "tvShows", "videogames"]
        let labels = ["Books", "Comics", "Mangas", "Movies", "TV Shows", "Videogames"]
        for (id, label) in zip(ids, labels) {
            let cell = app.buttons["home.section.\(id)"]
            XCTAssertTrue(cell.waitForExistence(timeout: 5))
            XCTAssertTrue(cell.label.contains(label))
        }
        let settings = app.buttons["home.settings"]
        XCTAssertTrue(settings.exists)
        XCTAssertTrue(settings.label.contains("Settings"))
    }

    @MainActor
    func testOpeningASectionShowsItsEmptyState() {
        let app = XCUIApplication(); app.launch()
        app.buttons["home.section.tvShows"].tap()
        XCTAssertTrue(app.navigationBars["TV Shows"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.otherElements["section.placeholder"].exists || app.staticTexts["No items yet"].exists)
        snapshot(app, named: "02-Section-TVShows")
    }
}
