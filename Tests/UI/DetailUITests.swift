import XCTest

final class DetailUITests: XCTestCase {
    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestingInMemoryStore", "-seedSampleCatalog"]
        app.launch()
        return app
    }

    @MainActor
    private func openSection(_ id: String, title: String) -> XCUIApplication {
        let app = launch()
        tap("home.section.\(id)", in: app)
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 15))
        openAll(in: app)
        return app
    }

    @MainActor
    private func tap(_ id: String, in app: XCUIApplication,
                     file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[id].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 15), "\(id) missing", file: file, line: line)
        button.tap()
    }

    @MainActor
    private func cell(_ title: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label BEGINSWITH %@", "grid.item.", title)).firstMatch
    }

    @MainActor
    private func openItem(_ title: String, in app: XCUIApplication,
                          file: StaticString = #filePath, line: UInt = #line) {
        let found = cell(title, in: app)
        XCTAssertTrue(found.waitForExistence(timeout: 15), "no cell \(title)", file: file, line: line)
        for _ in 0..<4 where !found.isHittable { app.swipeUp() }
        found.tap()
        expectTitle(title, in: app, file: file, line: line)
    }

    @MainActor
    private func expectTitle(_ title: String, in app: XCUIApplication,
                             file: StaticString = #filePath, line: UInt = #line) {
        let text = app.staticTexts["detail.title"]
        XCTAssertTrue(text.waitForExistence(timeout: 15), "no detail screen", file: file, line: line)
        XCTAssertEqual(text.label, title, file: file, line: line)
    }

    @MainActor
    private func goBack(in app: XCUIApplication) {
        let back = app.navigationBars.buttons["BackButton"].firstMatch
        if back.waitForExistence(timeout: 5) {
            back.tap()
        } else {
            app.navigationBars.firstMatch.buttons.element(boundBy: 0).tap()
        }
        XCTAssertTrue(app.staticTexts["detail.title"].waitForNonExistence(timeout: 15))
    }

    @MainActor
    private func expectCells(_ expected: Int, in app: XCUIApplication,
                             file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            if cellSnapshots(in: app).count == expected { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        XCTFail("expected \(expected) cells: \(cellLabels(in: app))", file: file, line: line)
    }

    /// The count shown on a value row of the filter sheet.
    @MainActor
    private func count(_ id: String, in app: XCUIApplication) -> String? {
        let row = app.buttons[id]
        XCTAssertTrue(row.waitForExistence(timeout: 15), "\(id) missing")
        return row.value as? String
    }

    /// Opens the delete confirmation from the detail menu.
    @MainActor
    private func askToDelete(_ title: String, in app: XCUIApplication,
                             file: StaticString = #filePath, line: UInt = #line) {
        tap("detail.more", in: app)
        XCTAssertTrue(app.buttons["Change Cover"].waitForExistence(timeout: 15), file: file, line: line)
        // The seeded items have no cover to remove.
        XCTAssertFalse(app.buttons["Remove Cover"].exists, file: file, line: line)
        app.buttons["Delete"].firstMatch.tap()
        let question = app.staticTexts["Delete \"\(title)\"? This can't be undone."]
        XCTAssertTrue(question.waitForExistence(timeout: 15), "no confirmation", file: file, line: line)
        XCTAssertTrue(app.buttons["Change Cover"].waitForNonExistence(timeout: 15), file: file, line: line)
    }

    /// Opens a book that was seeded with a generated cover.
    @MainActor
    private func openCoveredBook(_ title: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestingInMemoryStore", "-seedSampleCatalog", "-uiTestingSeedCovers"]
        app.launch()
        tap("home.section.books", in: app)
        openAll(in: app)
        openItem(title, in: app)
        return app
    }

    /// Waits for the image (the placeholder is 2:3), then checks the cover fits its box.
    @MainActor
    private func expectFittingCover(heightPerWidth ratio: CGFloat, in app: XCUIApplication,
                                    file: StaticString = #filePath, line: UInt = #line) {
        let cover = app.descendants(matching: .any)["detail.cover"].firstMatch
        XCTAssertTrue(cover.waitForExistence(timeout: 15), "no cover", file: file, line: line)
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline, abs(cover.frame.height / cover.frame.width - ratio) > 0.02 {
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        let frame = cover.frame
        let title = app.staticTexts["detail.title"].frame
        XCTAssertEqual(frame.height / frame.width, ratio, accuracy: 0.02,
                       "cover is not in its own shape: \(frame)", file: file, line: line)
        XCTAssertLessThanOrEqual(frame.height, 391, "cover too tall: \(frame)", file: file, line: line)
        XCTAssertLessThanOrEqual(frame.width, 261, "cover too wide: \(frame)", file: file, line: line)
        XCTAssertLessThanOrEqual(frame.maxY, title.minY, "cover \(frame) overlaps title \(title)",
                                 file: file, line: line)
    }

    @MainActor
    private func openCoverSources(in app: XCUIApplication) {
        tap("detail.more", in: app)
        tap("Change Cover", in: app)
        XCTAssertTrue(app.buttons["Choose from Photos"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Choose from Files"].exists)
    }

    /// Picks a source and checks that its picker comes up over the detail screen.
    @MainActor
    private func openPicker(_ source: String, screenshot: String, in app: XCUIApplication) {
        app.buttons[source].tap()
        XCTAssertTrue(app.buttons[source].waitForNonExistence(timeout: 15))
        // The picker is another process's view: give it time to draw.
        RunLoop.current.run(until: Date().addingTimeInterval(5))
        snapshot(app, named: screenshot)
        let more = app.buttons["detail.more"]
        XCTAssertFalse(more.exists && more.isHittable, "\(source) did not open a picker")
    }

    @MainActor
    func testTallCoverFitsAndPhotosOpensFromTheMenu() {
        let app = openCoveredBook("Dune")
        expectFittingCover(heightPerWidth: 2, in: app)
        snapshot(app, named: "06d-Detail-TallCover")
        openCoverSources(in: app)
        snapshot(app, named: "06f-Cover-Source")
        openPicker("Choose from Photos", screenshot: "06g-Photos-Picker", in: app)
    }

    @MainActor
    func testWideCoverFitsAndFilesOpensFromTheMenu() {
        let app = openCoveredBook("Neuromancer")
        expectFittingCover(heightPerWidth: 2.0 / 3.0, in: app)
        snapshot(app, named: "06e-Detail-WideCover")
        openCoverSources(in: app)
        openPicker("Choose from Files", screenshot: "06h-Files-Picker", in: app)
    }

    @MainActor
    func testChangingStatusUpdatesFilterCounts() {
        let app = openSection("books", title: "Books")
        tap("section.filter", in: app)
        tap("filter.dimension.status", in: app)
        XCTAssertEqual(count("filter.value.status.Read", in: app), "3")
        XCTAssertEqual(count("filter.value.status.Unread", in: app), "3")
        tap("filter.value.status.Unread", in: app)
        expectCells(3, in: app)

        openItem("Project Hail Mary", in: app)
        let unread = app.buttons["detail.status.unread"]
        let read = app.buttons["detail.status.read"]
        XCTAssertTrue(unread.isSelected)
        XCTAssertFalse(read.isSelected)
        XCTAssertTrue(app.buttons["detail.status.beingRead"].exists)
        read.tap()
        XCTAssertTrue(read.wait(for: \.isSelected, toEqual: true, timeout: 15))
        XCTAssertFalse(unread.isSelected)
        snapshot(app, named: "06-Detail-Book")
        // The item left the filtered grid, but its screen stays.
        expectTitle("Project Hail Mary", in: app)

        goBack(in: app)
        expectCells(2, in: app)
        let chip = app.buttons["filter.active.status"]
        XCTAssertEqual(chip.label, "Remove filter Status: Unread")
        chip.tap()
        expectCells(8, in: app)

        tap("section.filter", in: app)
        tap("filter.dimension.status", in: app)
        XCTAssertEqual(count("filter.value.status.Read", in: app), "4")
        XCTAssertEqual(count("filter.value.status.Unread", in: app), "2")
    }

    @MainActor
    func testDeleteItemRemovesItFromGrid() {
        let app = openSection("books", title: "Books")
        expectCells(8, in: app)
        openItem("Dune", in: app)
        askToDelete("Dune", in: app)
        snapshot(app, named: "06c-Delete-Confirm")
        app.buttons["Delete"].firstMatch.tap()

        XCTAssertTrue(app.staticTexts["detail.title"].waitForNonExistence(timeout: 15))
        expectCells(7, in: app)
        XCTAssertFalse(cell("Dune", in: app).exists)
    }

    @MainActor
    func testDetailShowsOnlyYear() {
        let app = openSection("videogames", title: "Videogames")
        openItem("Persona 5 Royal", in: app)
        XCTAssertEqual(app.staticTexts["detail.year"].label, "(2019)")
        XCTAssertFalse(app.staticTexts["detail.added"].exists, "the date added is shown")
        // The platform is shown by its short code.
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "detail.field.platform")
            .matching(NSPredicate(format: "label CONTAINS %@", "PS4")).firstMatch.exists, "no PS4")

        let month = "January|February|March|April|May|June|July|August|September|October|November|December"
            + "|Jan|Feb|Mar|Apr|Jun|Jul|Aug|Sep|Oct|Nov|Dec"
        let date = "(?s).*(\\b(\(month))\\b|\\d{1,4}[/.-]\\d{1,2}[/.-]\\d{1,4}).*"
        let dated = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", date))
        XCTAssertEqual(dated.count, 0, "a full date is shown")
        snapshot(app, named: "06b-Detail-Game")
    }

    @MainActor
    func testItemScreenHasNoNotesAndNoViewerWithoutACover() {
        let app = openSection("videogames", title: "Videogames")
        // Seeded with a note and without a cover.
        openItem("Fixture Quest", in: app)
        XCTAssertEqual(app.staticTexts["detail.year"].label, "(1995)")
        XCTAssertFalse(app.staticTexts["detail.added"].exists, "the date added is shown")
        XCTAssertFalse(app.descendants(matching: .any)["detail.notes"].exists, "notes are shown")
        XCTAssertFalse(app.staticTexts["Notes"].exists)

        app.descendants(matching: .any)["detail.cover"].firstMatch.tap()
        XCTAssertFalse(app.descendants(matching: .any)["cover.viewer"].waitForExistence(timeout: 5),
                       "a viewer opened with no cover to show")
    }

    @MainActor
    func testCoverOpensFullScreenZoomsAndCloses() {
        let app = openCoveredBook("Dune")
        expectFittingCover(heightPerWidth: 2, in: app)
        snapshot(app, named: "10-Detail")

        let cover = app.descendants(matching: .any)["detail.cover"].firstMatch
        let viewer = app.descendants(matching: .any)["cover.viewer"].firstMatch
        let image = app.images["cover.viewer.image"]
        cover.tap()
        XCTAssertTrue(viewer.waitForExistence(timeout: 15), "no viewer")
        XCTAssertTrue(image.waitForExistence(timeout: 15), "no image in the viewer")
        // Nothing to close it with but the image itself.
        XCTAssertEqual(viewer.descendants(matching: .button).count, 0, "a button in the viewer")
        XCTAssertFalse(app.buttons["cover.viewer.close"].exists, "a close button")
        let fitted = image.frame
        // The whole image, in its own shape.
        XCTAssertEqual(fitted.height / fitted.width, 2, accuracy: 0.02, "not fitted: \(fitted)")
        XCTAssertLessThanOrEqual(fitted.width, app.frame.width + 1)
        XCTAssertLessThanOrEqual(fitted.height, app.frame.height + 1)
        snapshot(app, named: "10b-Cover-Viewer")

        // Pinching far beyond the limit stops at four times the fitted size.
        image.pinch(withScale: 10, velocity: 5)
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        let zoomed = image.frame
        XCTAssertGreaterThan(zoomed.width, fitted.width * 1.5, "no zoom: \(zoomed)")
        XCTAssertLessThanOrEqual(zoomed.width, fitted.width * 4 + 2, "zoomed past 4x: \(zoomed)")

        // A single tap closes it, zoomed in or not.
        image.tap()
        XCTAssertTrue(viewer.waitForNonExistence(timeout: 15), "a tap did not dismiss")
        expectTitle("Dune", in: app)

        // It opens fitted again; a double tap zooms in and back out.
        cover.tap()
        XCTAssertTrue(viewer.waitForExistence(timeout: 15), "no viewer the second time")
        XCTAssertTrue(image.waitForExistence(timeout: 15))
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        XCTAssertEqual(image.frame.width, fitted.width, accuracy: 2, "not fitted again")
        image.doubleTap()
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        XCTAssertEqual(image.frame.width, fitted.width * 2.5, accuracy: 4, "double tap did not zoom")
        XCTAssertTrue(viewer.exists, "the double tap closed the viewer")
        image.doubleTap()
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        XCTAssertEqual(image.frame.width, fitted.width, accuracy: 2, "double tap did not zoom out")

        // A swipe down closes it.
        app.swipeDown()
        XCTAssertTrue(viewer.waitForNonExistence(timeout: 15), "swipe down did not dismiss")
        expectTitle("Dune", in: app)
    }

    @MainActor
    func testCoverTakesTapsOnlyWhereItShows() {
        let app = openCoveredBook("Dune")
        expectFittingCover(heightPerWidth: 2, in: app)
        let cover = app.descendants(matching: .any)["detail.cover"].firstMatch
        let viewer = app.descendants(matching: .any)["cover.viewer"].firstMatch

        // The very top of the cover opens it.
        cover.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.03)).tap()
        XCTAssertTrue(viewer.waitForExistence(timeout: 15), "the top of the cover did not open the viewer: "
                      + "cover \(cover.frame), bar \(app.navigationBars.firstMatch.frame)")
        app.images["cover.viewer.image"].firstMatch.tap()
        XCTAssertTrue(viewer.waitForNonExistence(timeout: 15), "the viewer did not close")
        expectTitle("Dune", in: app)

        // Scrolled under the navigation bar, the cover takes no taps there.
        let bar = app.navigationBars.firstMatch.frame
        let distance = cover.frame.minY - bar.minY
        let start = cover.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -distance)))
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        let under = cover.frame
        XCTAssertLessThan(under.minY, bar.maxY - 20, "the cover is not under the bar: \(under) \(bar)")
        XCTAssertGreaterThan(under.maxY, bar.maxY + 20, "the cover scrolled away: \(under) \(bar)")
        let origin = app.coordinate(withNormalizedOffset: .zero)
        origin.withOffset(CGVector(dx: under.midX, dy: bar.maxY - 8)).tap()
        XCTAssertFalse(viewer.waitForExistence(timeout: 3), "a tap on the bar opened the viewer")
        let more = app.buttons["detail.more"].firstMatch.frame
        origin.withOffset(CGVector(dx: more.minX - 6, dy: more.maxY + 2)).tap()
        XCTAssertFalse(viewer.waitForExistence(timeout: 3), "a tap near the menu opened the viewer")
    }

    @MainActor
    func testPanningWhileZoomedMovesTheImage() {
        let app = openCoveredBook("Dune")
        expectFittingCover(heightPerWidth: 2, in: app)
        let viewer = app.descendants(matching: .any)["cover.viewer"].firstMatch
        let image = app.images["cover.viewer.image"]
        app.descendants(matching: .any)["detail.cover"].firstMatch.tap()
        XCTAssertTrue(image.waitForExistence(timeout: 15), "no viewer")
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        let fitted = image.frame

        image.doubleTap()
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        let zoomed = image.frame
        XCTAssertGreaterThan(zoomed.width, fitted.width * 2, "double tap did not zoom: \(zoomed)")

        // While zoomed in, a swipe down moves the image and does not close.
        app.swipeDown()
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08))
        top.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)))
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        XCTAssertTrue(viewer.exists, "a pan while zoomed closed the viewer")
        XCTAssertGreaterThan(image.frame.minY, zoomed.minY + 20, "the image did not move: \(image.frame)")
        // Nor does pinching in, while still zoomed.
        image.pinch(withScale: 0.7, velocity: -1)
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        XCTAssertTrue(viewer.exists, "pinching in while zoomed closed the viewer")

        // Back to the fitted size, a swipe down closes it.
        if image.frame.width > fitted.width + 2 { image.doubleTap() }
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        XCTAssertEqual(image.frame.width, fitted.width, accuracy: 2, "not fitted again")
        app.swipeDown()
        XCTAssertTrue(viewer.waitForNonExistence(timeout: 15), "swipe down did not dismiss")
        expectTitle("Dune", in: app)
    }

    @MainActor
    func testMenuOpensTheMenuAndNotTheViewer() {
        let app = openCoveredBook("Dune")
        expectFittingCover(heightPerWidth: 2, in: app)
        tap("detail.more", in: app)
        XCTAssertTrue(app.buttons["Change Cover"].waitForExistence(timeout: 15), "no menu")
        XCTAssertFalse(app.descendants(matching: .any)["cover.viewer"].waitForExistence(timeout: 3),
                       "the menu button opened the viewer")
        // The tap that closes the menu is not also a tap on the cover under it.
        let cover = app.descendants(matching: .any)["detail.cover"].firstMatch
        cover.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["Change Cover"].waitForNonExistence(timeout: 15), "the menu stayed open")
        XCTAssertFalse(app.descendants(matching: .any)["cover.viewer"].waitForExistence(timeout: 3),
                       "the tap that closed the menu opened the viewer")
    }

    @MainActor
    func testGameDetailShowsPlatformThenRegion() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestingInMemoryStore", "-seedShowcase"]
        app.launch()
        let tab = app.tabBars.buttons["Search"]
        XCTAssertTrue(tab.waitForExistence(timeout: 15))
        tab.tap()
        let field = app.searchFields["Search All Items"]
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        field.tap()
        field.typeText("Example Racer\n")
        let result = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "search.result.", "Example Racer")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 15))
        result.tap()
        expectTitle("Example Racer", in: app)

        let fields = app.descendants(matching: .any)
        let platform = fields.matching(identifier: "detail.field.platform")
            .matching(NSPredicate(format: "label CONTAINS %@", "3DS")).firstMatch
        let region = fields.matching(identifier: "detail.field.region")
            .matching(NSPredicate(format: "label CONTAINS %@", "NTSC-U")).firstMatch
        XCTAssertTrue(platform.waitForExistence(timeout: 15),
                      "no 3DS: \(fields.matching(identifier: "detail.field.platform").allElementsBoundByIndex.map(\.label))")
        XCTAssertTrue(region.waitForExistence(timeout: 15),
                      "no NTSC-U: \(fields.matching(identifier: "detail.field.region").allElementsBoundByIndex.map(\.label))")
        XCTAssertGreaterThan(region.frame.minY, platform.frame.minY, "region is not below platform")
        for _ in 0..<3 where !region.isHittable { app.swipeUp() }
        snapshot(app, named: "18-Game-Detail")
    }

    @MainActor
    func testSearchResultOpensDetailForEditingAndDeleting() {
        let app = launch()
        let tab = app.tabBars.buttons["Search"]
        XCTAssertTrue(tab.waitForExistence(timeout: 15))
        tab.tap()
        let field = app.searchFields["Search All Items"]
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        field.tap()
        field.typeText("fixture quest")
        let result = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "search.result.", "Fixture Quest")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 15))
        result.tap()
        expectTitle("Fixture Quest", in: app)

        tap("detail.edit", in: app)
        XCTAssertTrue(app.navigationBars["Edit"].waitForExistence(timeout: 15))
        let title = app.textFields["editor.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 15))
        title.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        title.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Fixture Quest".count)
                       + "Radical Dreamers\n")
        app.buttons["editor.save"].tap()
        XCTAssertTrue(app.buttons["editor.save"].waitForNonExistence(timeout: 15))
        // The new title no longer matches the search, but the screen stays.
        expectTitle("Radical Dreamers", in: app)

        askToDelete("Radical Dreamers", in: app)
        app.buttons["Delete"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["detail.title"].waitForNonExistence(timeout: 15))
        XCTAssertFalse(result.exists)
    }
}
