import XCTest

/// Attaches a screenshot to the test result; CI exports attachments as PNGs.
/// Names carry a two-digit order prefix (e.g. "01-Home").
@MainActor
func snapshot(_ app: XCUIApplication, named name: String) {
    let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    XCTContext.runActivity(named: "Screenshot \(name)") { activity in
        activity.add(attachment)
    }
}
