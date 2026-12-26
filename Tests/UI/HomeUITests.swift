import XCTest

final class HomeUITests: XCTestCase {
    private let ids = ["books", "comics", "mangas", "movies", "tvShows", "videogames"]
    private let labels = ["Books", "Comics", "Mangas", "Movies", "TV Shows", "Videogames"]
    private let tabs = ["Library", "Add", "Search", "Settings"]

    /// Launches with an in-memory store; `seed` adds the sample catalog.
    @MainActor
    private func launch(seed: Bool = false, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestingInMemoryStore"] + (seed ? ["-seedSampleCatalog"] : []) + extra
        app.launch()
        return app
    }

    @MainActor
    private func tile(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons["home.section.\(id)"]
    }

    @MainActor
    private func tab(_ label: String, in app: XCUIApplication) -> XCUIElement {
        app.tabBars.buttons[label]
    }

    @MainActor
    func testTabBarHasFourTabsInOrder() {
        let app = launch()
        let bar = app.tabBars.firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 15))
        for label in tabs { XCTAssertTrue(tab(label, in: app).waitForExistence(timeout: 15), "tab \(label) missing") }
        let buttons = bar.buttons.allElementsBoundByIndex
        XCTAssertEqual(buttons.count, 4)
        let ordered = buttons.sorted { $0.frame.minX < $1.frame.minX }.map(\.label)
        XCTAssertEqual(ordered, tabs)
        // `Tab.accessibilityIdentifier("tab.*")` is set in RootTabView, but on the iOS 26 simulator
        // (CI run 51655368866) `app.tabBars.buttons["tab.library"]` etc. did not exist, so tabs are
        // matched by label. Log what the buttons expose to keep that observation checkable.
        print("TAB-IDENTIFIERS:", buttons.map { "\($0.label)=\($0.identifier)" })
    }

    @MainActor
    func testLibraryShowsSixTilesInTwoColumns() {
        let app = launch(seed: true)
        for (id, label) in zip(ids, labels) {
            let t = tile(id, in: app)
            XCTAssertTrue(t.waitForExistence(timeout: 15), "tile \(id) missing")
            XCTAssertTrue(t.label.contains(label), "tile \(id) label was \(t.label)")
        }
        XCTAssertTrue(app.navigationBars["Content"].exists)
        let left = ids.prefix(3).map { tile($0, in: app).frame }
        let right = ids.suffix(3).map { tile($0, in: app).frame }
        for column in [left, right] {
            XCTAssertEqual(Set(column.map { Int($0.minX.rounded()) }).count, 1, "column not aligned: \(column)")
            XCTAssertEqual(column.map(\.minY), column.map(\.minY).sorted())
            XCTAssertEqual(Set(column.map(\.minY)).count, 3, "tiles overlap vertically: \(column)")
        }
        XCTAssertGreaterThan(right[0].minX, left[0].maxX)
        // Rows line up across the two columns.
        for row in 0..<3 { XCTAssertEqual(left[row].minY, right[row].minY, accuracy: 1) }
        // Nothing touches the screen edges.
        let screen = app.windows.firstMatch.frame
        XCTAssertGreaterThan(left[0].minX, screen.minX + 8)
        XCTAssertLessThan(right[0].maxX, screen.maxX - 8)
        snapshot(app, named: "01-Library")
    }

    @MainActor
    func testOpeningASectionShowsItsEmptyState() {
        let app = launch()
        let t = tile("tvShows", in: app)
        XCTAssertTrue(t.waitForExistence(timeout: 15))
        t.tap()
        XCTAssertTrue(app.navigationBars["TV Shows"].waitForExistence(timeout: 15))
        // A status with no items shows 0 and opens an empty-state view.
        let watching = app.buttons["sectionhome.status.watching"]
        XCTAssertTrue(watching.waitForExistence(timeout: 15))
        XCTAssertEqual(watching.value as? String, "0")
        watching.tap()
        XCTAssertTrue(app.staticTexts["No Items"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Nothing is marked Watching."].exists)
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        openAll(in: app)
        XCTAssertTrue(app.staticTexts["No TV Shows Yet"].waitForExistence(timeout: 15))
    }

    @MainActor
    func testEveryTilePushesItsSectionPage() {
        let app = launch()
        for (id, label) in zip(ids, labels) {
            let t = tile(id, in: app)
            XCTAssertTrue(t.waitForExistence(timeout: 15), "tile \(id) missing")
            t.tap()
            let bar = app.navigationBars[label]
            XCTAssertTrue(bar.waitForExistence(timeout: 15), "tile \(id) did not push its section page")
            bar.buttons.firstMatch.tap()
            XCTAssertTrue(app.navigationBars["Content"].waitForExistence(timeout: 15))
        }
    }

    @MainActor
    func testSearchTabFindsItemInAnySection() {
        let app = launch(seed: true)
        let searchTab = tab("Search", in: app)
        XCTAssertTrue(searchTab.waitForExistence(timeout: 15))
        searchTab.tap()
        XCTAssertTrue(app.staticTexts["Search Your Catalog"].waitForExistence(timeout: 15))
        let field = app.searchFields["Search All Items"]
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        field.tap()
        field.typeText("chrono")
        let result = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "search.result.", "Chrono Trigger")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 15))
        // A cover in the grid, not a full-width row.
        XCTAssertLessThan(result.frame.width, app.windows.firstMatch.frame.width / 2)
        XCTAssertTrue(app.staticTexts["Videogames"].exists)
        XCTAssertEqual(app.staticTexts["search.count.videogames"].label, "1")

        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "chrono".count) + "zzzz")
        let noResults = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "No Results")).firstMatch
        XCTAssertTrue(noResults.waitForExistence(timeout: 15))

        // Many matches, with the keyboard closed, for the screenshot.
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "zzzz".count) + "d\n")
        XCTAssertTrue(noResults.waitForNonExistence(timeout: 15))
        snapshot(app, named: "14-Search-Covers")
    }

    @MainActor
    func testAddTabListsSixSections() {
        let app = launch()
        let addTab = tab("Add", in: app)
        XCTAssertTrue(addTab.waitForExistence(timeout: 15))
        addTab.tap()
        XCTAssertTrue(app.navigationBars["Add"].waitForExistence(timeout: 15))
        for (id, label) in zip(ids, labels) {
            let row = app.buttons["add.section.\(id)"]
            XCTAssertTrue(row.waitForExistence(timeout: 15), "add row \(id) missing")
            XCTAssertTrue(row.label.contains(label))
        }
        let ys = ids.map { app.buttons["add.section.\($0)"].frame.minY }
        XCTAssertEqual(ys, ys.sorted())
        snapshot(app, named: "01c-Add")
        app.buttons["add.section.movies"].tap()
        XCTAssertTrue(app.staticTexts["Add Movie"].waitForExistence(timeout: 15))
    }

    @MainActor
    func testHomeIsEnglishOnItalianDevice() {
        let app = launch(extra: ["-AppleLanguages", "(it)", "-AppleLocale", "it_IT"])
        for (id, label) in zip(ids, labels) {
            let t = tile(id, in: app)
            XCTAssertTrue(t.waitForExistence(timeout: 15))
            XCTAssertTrue(t.label.contains(label))
        }
        XCTAssertTrue(app.navigationBars["Content"].exists)
        for label in tabs { XCTAssertTrue(tab(label, in: app).exists, "tab \(label) missing") }
    }
}
