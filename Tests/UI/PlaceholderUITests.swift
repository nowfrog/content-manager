import XCTest

final class LaunchUITests: XCTestCase {
    @MainActor
    func testAppLaunches() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["Content Manager"].waitForExistence(timeout: 10))
    }
}
