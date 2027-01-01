import Testing
import UIKit
@testable import ContentManager

@MainActor
struct GamePlatformTests {
    @Test func everyCodeInSpecOrder() {
        #expect(GamePlatform.allCases.map(\.code) == [
            "GB", "GBA", "GBC", "GCN", "iOS", "NES", "3DS", "N64", "DS", "Switch", "Switch 2", "PC",
            "PS2", "PS3", "PS5", "PSP", "SNES", "Wii", "Wii U",
        ])
        #expect(GamePlatform.nswitch2.imageName == "platform.nswitch2")
        // A stored code stays as it is.
        for platform in GamePlatform.allCases {
            #expect(GamePlatform.resolve(platform.code) == platform)
        }
    }

    @Test(arguments: [
        ("Nintendo DS", "DS"), ("Nintendo 3DS", "3DS"), ("Nintendo Switch", "Switch"),
        ("Nintendo Switch 2", "Switch 2"), ("Switch", "Switch"), ("GameCube", "GCN"),
        ("nintendo gamecube", "GCN"), ("Game Boy Advance", "GBA"), ("Game Boy Color", "GBC"),
        ("Game Boy", "GB"), ("Super Nintendo", "SNES"), ("Super Nintendo Entertainment System", "SNES"),
        ("NES", "NES"), ("Nintendo Entertainment System", "NES"), ("Nintendo 64", "N64"), ("PSP", "PSP"),
        ("PlayStation Portable", "PSP"), ("PlayStation 2", "PS2"), ("PlayStation 3", "PS3"),
        ("PlayStation 5", "PS5"), ("PC", "PC"), ("PC (Microsoft Windows)", "PC"), ("iOS", "iOS"),
        ("Wii", "Wii"), ("Wii U", "Wii U"), ("  NINTENDO   switch ", "Switch"), ("Pláystation 5", "PS5"),
    ])
    func aliasesResolve(stored: String, code: String) {
        #expect(GamePlatform.displayName(stored) == code)
    }

    @Test func unknownStaysAsIs() {
        #expect(GamePlatform.resolve(" Example Console ") == nil)
        #expect(GamePlatform.displayName(" Example Console ") == "Example Console")
        #expect(GamePlatform.resolve("") == nil)
        #expect(GamePlatform.displayName("  ") == "")
    }

    @Test func everyPlatformHasAnAsset() {
        // The app's bundle, not the test bundle.
        let bundle = Bundle(for: CatalogItem.self)
        for platform in GamePlatform.allCases {
            #expect(UIImage(named: platform.imageName, in: bundle, compatibleWith: nil) != nil,
                    "no image for \(platform.code)")
        }
    }
}
