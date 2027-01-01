import Testing
import UIKit
@testable import ContentManager

@MainActor
struct GamePlatformTests {
    @Test func everyCodeInSpecOrder() {
        #expect(GamePlatform.allCases.map(\.code) == [
            "GB", "GBA", "GBC", "GCN", "iOS", "NES", "3DS", "N64", "DS", "Switch", "Switch 2", "PC",
            "PS2", "PS3", "PS4", "PS5", "PSP", "SNES", "Wii", "Wii U",
        ])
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
        ("PlayStation Portable", "PSP"), ("PlayStation 2", "PS2"), ("PlayStation 3", "PS3"), ("PlayStation 4", "PS4"),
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

    @Test func assetsAreNamedByShortCode() {
        #expect(GamePlatform.allCases.map(\.imageName) == [
            "gb", "gba", "gbc", "gcn", "ios", "nes", "3ds", "n64", "ds", "switch", "switch2", "pc",
            "ps2", "ps3", "ps4", "ps5", "psp", "snes", "wii", "wiiu",
        ].map { "platform-\($0)" })
    }

    @Test func iconFollowsTheStoredPlatform() {
        #expect(PlatformIcon.imageName(for: "PlayStation 5") == "platform-ps5")
        #expect(PlatformIcon.imageName(for: "Switch 2") == "platform-switch2")
        #expect(PlatformIcon.imageName(for: "Example Console") == "platform-other")
        #expect(PlatformIcon.imageName(for: "") == "platform-other")
    }

    @Test func everyIconHasAnAssetThatDraws() throws {
        // The app's bundle, not the test bundle.
        let bundle = Bundle(for: CatalogItem.self)
        for name in GamePlatform.allCases.map(\.imageName) + [PlatformIcon.otherImageName] {
            let image = try #require(UIImage(named: name, in: bundle, compatibleWith: nil), "no image named \(name)")
            #expect(image.renderingMode == .alwaysTemplate, "\(name) can't be tinted")
            // A template shows only its shape: neither nothing nor a filled square.
            let alphas = try alphas(of: image)
            let opaque = alphas.indices.filter { alphas[$0] > 127 }
            guard !opaque.isEmpty else {
                Issue.record("\(name) is blank")
                continue
            }
            // Within the box the shape spans, part must stay see-through.
            let columns = opaque.map { $0 % side }, rows = opaque.map { $0 / side }
            let box = (columns.max()! - columns.min()! + 1) * (rows.max()! - rows.min()! + 1)
            let seeThrough = Double(box - opaque.count) / Double(box)
            #expect(seeThrough >= 0.1, "\(name) is a solid block")
        }
    }

    /// The side of the square the icons are measured in: fine enough for the narrow gaps between shapes.
    private let side = 512

    private func alphas(of image: UIImage) throws -> [UInt8] {
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        try pixels.withUnsafeMutableBytes { buffer in
            let context = try #require(CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            UIGraphicsPushContext(context)
            defer { UIGraphicsPopContext() }
            image.draw(in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        return stride(from: 3, to: pixels.count, by: 4).map { pixels[$0] }
    }
}
