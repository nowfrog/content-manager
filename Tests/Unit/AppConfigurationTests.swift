import Foundation
import Testing
@testable import ContentManager

@Test func bundleIdentifierIsStable() {
    #expect(Bundle.main.bundleIdentifier == "com.nowfrog.contentmanager")
}

@Test func developmentRegionIsEnglish() {
    #expect(Bundle.main.infoDictionary?["CFBundleDevelopmentRegion"] as? String == "en")
}

@Test func exportsCanBeCopiedIntoTheAppInFiles() {
    #expect(Bundle.main.infoDictionary?["UIFileSharingEnabled"] as? Bool == true)
    #expect(Bundle.main.infoDictionary?["LSSupportsOpeningDocumentsInPlace"] as? Bool == true)
}

@MainActor @Test func backgroundRefreshIsDeclared() throws {
    let info = try #require(Bundle.main.infoDictionary)
    let bundleID = try #require(Bundle.main.bundleIdentifier)
    #expect((info["UIBackgroundModes"] as? [String])?.contains("fetch") == true)
    #expect((info["BGTaskSchedulerPermittedIdentifiers"] as? [String])?.contains(bundleID + ".refresh") == true)
    #expect(RefreshCoordinator.taskIdentifier == bundleID + ".refresh")
}
