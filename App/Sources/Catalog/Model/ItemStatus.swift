import SwiftUI

enum ItemStatus: String, Codable, CaseIterable, Sendable {
    // Declared in the order the sections list them: the status filter ranks by it.
    case upcoming
    case unread, beingRead, read
    case didntWatch, watching, watched
    case backlog, playing, played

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
    /// The SF Symbol shown beside the status's name.
    var systemImage: String {
        switch self {
        case .upcoming: "calendar.badge.clock"
        case .unread: "book.closed"
        case .beingRead: "bookmark"
        case .read, .played: "checkmark"
        case .didntWatch: "video.slash"
        case .watching: "popcorn"
        case .watched: "video"
        case .backlog: "tray"
        case .playing: "gamecontroller"
        }
    }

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
