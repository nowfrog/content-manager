import Foundation
import Testing
@testable import ContentManager

@Test func bundleIdentifierIsStable() {
    #expect(Bundle.main.bundleIdentifier == "com.nowfrog.contentmanager")
}

@Test func developmentRegionIsEnglish() {
    #expect(Bundle.main.infoDictionary?["CFBundleDevelopmentRegion"] as? String == "en")
}
