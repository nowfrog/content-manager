import SwiftUI

enum ItemStatus: String, Codable, CaseIterable, Sendable {
    case unread, beingRead, read
    case didntWatch, watching, watched
    case upcoming, backlog, playing, played

    var title: String {
        switch self {
        case .unread: "Unread"
        case .beingRead: "Being Read"
        case .read: "Read"
        case .didntWatch: "Didn't Watch"
        case .watching: "Watching"
        case .watched: "Watched"
        case .upcoming: "Upcoming"
        case .backlog: "Backlog"
        case .playing: "Playing"
        case .played: "Played"
        }
    }
}

/// The color a status is shown in.
enum StatusTone: String {
    case red, yellow, green, blue
}

extension ItemStatus {
    var tone: StatusTone {
        switch self {
        case .unread, .didntWatch, .backlog: .red
        case .beingRead, .watching, .playing: .yellow
        case .read, .watched, .played: .green
        case .upcoming: .blue
        }
    }

    var color: Color {
        switch tone {
        case .red: .red
        case .yellow: .yellow
        case .green: .green
        case .blue: .blue
        }
    }
}
