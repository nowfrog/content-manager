import SwiftUI

/// The platforms shown with a short code, each able to have an icon of its own.
/// Stored values stay as they are: they are converted only for display and filtering.
enum GamePlatform: String, CaseIterable, Sendable {
    case gb, gba, gbc, gcn, ios, nes, n3ds, n64, ds, nswitch, nswitch2, pc, ps2, ps3, ps5, psp, snes, wii, wiiu

    var code: String {
        switch self {
        case .gb: "GB"
        case .gba: "GBA"
        case .gbc: "GBC"
        case .gcn: "GCN"
        case .ios: "iOS"
        case .nes: "NES"
        case .n3ds: "3DS"
        case .n64: "N64"
        case .ds: "DS"
        case .nswitch: "Switch"
        case .nswitch2: "Switch 2"
        case .pc: "PC"
        case .ps2: "PS2"
        case .ps3: "PS3"
        case .ps5: "PS5"
        case .psp: "PSP"
        case .snes: "SNES"
        case .wii: "Wii"
        case .wiiu: "Wii U"
        }
    }

    /// The asset that is the platform's icon, once the catalog of images has one by this name.
    var imageName: String { "platform-\(code)" }

    /// The long names the platform also goes by: the backup converter's, then IGDB's.
    private var aliases: [String] {
        switch self {
        case .gb: ["Game Boy"]
        case .gba: ["Game Boy Advance"]
        case .gbc: ["Game Boy Color"]
        case .gcn: ["GameCube", "Nintendo GameCube"]
        case .nes: ["Nintendo Entertainment System"]
        case .n3ds: ["Nintendo 3DS"]
        case .n64: ["Nintendo 64"]
        case .ds: ["Nintendo DS"]
        case .nswitch: ["Nintendo Switch"]
        case .nswitch2: ["Nintendo Switch 2"]
        case .pc: ["PC (Microsoft Windows)"]
        case .ps2: ["PlayStation 2"]
        case .ps3: ["PlayStation 3"]
        case .ps5: ["PlayStation 5"]
        case .psp: ["PlayStation Portable"]
        case .snes: ["Super Nintendo", "Super Nintendo Entertainment System"]
        case .ios, .wii, .wiiu: []
        }
    }

    private static let byName = Dictionary(uniqueKeysWithValues: allCases.flatMap { platform in
        ([platform.code] + platform.aliases).map { (folded($0), platform) }
    })

    /// Case, diacritics and spacing don't tell two names apart.
    private static func folded(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    static func resolve(_ stored: String) -> GamePlatform? {
        byName[folded(stored)]
    }

    /// The short code, or the stored text when the platform isn't one of these.
    static func displayName(_ stored: String) -> String {
        resolve(stored)?.code ?? stored.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// The icon of a stored platform, tinted by the caller: its image asset when there is one,
/// a generic controller otherwise.
struct PlatformIcon: View {
    static let placeholder = "gamecontroller"

    enum Source: Equatable {
        case asset(String)
        case symbol(String)
    }

    let stored: String

    static func source(for stored: String,
                       hasAsset: (String) -> Bool = { UIImage(named: $0) != nil }) -> Source {
        guard let name = GamePlatform.resolve(stored)?.imageName, hasAsset(name) else {
            return .symbol(placeholder)
        }
        return .asset(name)
    }

    var body: some View {
        switch Self.source(for: stored) {
        case .asset(let name):
            Image(name)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: 24, height: 24)
                .accessibilityHidden(true)
        case .symbol(let name):
            Image(systemName: name)
                .accessibilityHidden(true)
        }
    }
}
