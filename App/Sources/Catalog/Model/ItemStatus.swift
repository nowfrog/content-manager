import Foundation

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
    var tone: StatusTone { .blue }
}
