import Foundation

enum GameRegion: String, Codable, CaseIterable, Sendable {
    case pal, ntsc, japan

    var title: String {
        switch self {
        case .pal: "PAL"
        case .ntsc: "NTSC-U"
        case .japan: "NTSC-J"
        }
    }
}
