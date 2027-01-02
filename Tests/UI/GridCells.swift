import XCTest

/// Reading the section grid, shared by the UI tests.
extension XCTestCase {
    /// From a section page, opens the grid with all of the section's items.
    @MainActor
    func openAll(in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let all = app.buttons["sectionhome.all"]
        XCTAssertTrue(all.waitForExistence(timeout: 15), "no section page", file: file, line: line)
        all.tap()
        let grid = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier IN %@", ["section.grid", "section.empty"])).firstMatch
        XCTAssertTrue(grid.waitForExistence(timeout: 15), "no grid", file: file, line: line)
    }

    /// Frames and labels of the cells, read from one snapshot so a grid that is still
    /// updating (search, re-sort, filter) cannot lose an element halfway through.
    @MainActor
    func cellSnapshots(in app: XCUIApplication) -> [(frame: CGRect, label: String)] {
        var found: [(frame: CGRect, label: String)] = []
        var pending: [any XCUIElementSnapshot] = (try? app.snapshot()).map { [$0] } ?? []
        while let element = pending.popLast() {
            if element.elementType == .button && element.identifier.hasPrefix("grid.item.") {
                found.append((frame: element.frame, label: element.label))
            }
            pending.append(contentsOf: element.children)
        }
        return found
    }

    /// Labels of the visible cells in reading order (top to bottom, left to right).
    @MainActor
    func cellLabels(in app: XCUIApplication) -> [String] {
        let ordered = cellSnapshots(in: app).sorted { a, b in
            if abs(a.frame.minY - b.frame.minY) > 1 { return a.frame.minY < b.frame.minY }
            return a.frame.minX < b.frame.minX
        }
        return ordered.map { $0.label }
    }
}
