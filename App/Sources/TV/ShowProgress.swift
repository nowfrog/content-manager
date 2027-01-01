import Foundation

/// Where a Watching show is listed (§4.3). A show is in exactly one group.
enum WatchingGroup: Equatable, Sendable {
    /// Every aired episode is watched.
    case upToDate
    /// At least one aired episode is not watched.
    case toWatch
    /// Not linked to TVmaze, so its episodes are unknown.
    case notLinked
}

/// One season of a show, with its episodes in number order.
struct SeasonProgress: Identifiable {
    let number: Int
    /// Aired episodes that are watched.
    let watched: Int
    let aired: Int
    let episodes: [TVEpisode]

    var id: Int { number }

    /// `"Season 1 (6/10)"`: watched over aired.
    var title: String {
        "Season \(number) (\(watched)/\(aired))"
    }
}

/// How far the user is in a show on a given day. An episode has aired once its day has come,
/// today included.
struct ShowProgress {
    let seasons: [SeasonProgress]
    /// The first aired episode not watched, by code.
    let nextToWatch: TVEpisode?
    /// The aired episodes not watched after `nextToWatch`.
    let leftAfterNext: Int
    /// The first episode after the last aired one; the first episode if none has aired.
    let nextUpcoming: TVEpisode?
    /// The last aired episode, by code.
    let latestAired: TVEpisode?
    let allAiredWatched: Bool
    let group: WatchingGroup

    init(show: CatalogItem, today: ReleaseDay) {
        let episodes = show.episodes.sorted { $0.code < $1.code }
        let unwatched = episodes.filter { Self.isAired($0, today: today) && !$0.watched }
        nextToWatch = unwatched.first
        leftAfterNext = max(unwatched.count - 1, 0)
        let lastAired = episodes.last(where: { Self.isAired($0, today: today) })
        latestAired = lastAired
        if let lastAired {
            nextUpcoming = episodes.first(where: { lastAired.code < $0.code })
        } else {
            nextUpcoming = episodes.first
        }
        allAiredWatched = unwatched.isEmpty
        if show.tvmazeID == nil {
            group = .notLinked
        } else {
            group = unwatched.isEmpty ? .upToDate : .toWatch
        }
        seasons = Dictionary(grouping: episodes, by: \.season)
            .sorted { $0.key < $1.key }
            .map { number, episodes in
                let aired = episodes.filter { Self.isAired($0, today: today) }
                return SeasonProgress(number: number, watched: aired.count(where: \.watched), aired: aired.count,
                                      episodes: episodes)
            }
    }

    static func isAired(_ episode: TVEpisode, today: ReleaseDay) -> Bool {
        guard let day = episode.airDay else { return false }
        return day <= today
    }

    /// `"S01E18 · +29 left"`, `"S01E18"` when it is the last one, or nil when nothing aired is left.
    var toWatchText: String? {
        guard let nextToWatch else { return nil }
        let code = nextToWatch.code.text
        return leftAfterNext > 0 ? "\(code) · +\(leftAfterNext) left" : code
    }

    /// `"S02E01 · in 76 days"`, `"S02E01 · TBA"` with no date, or `"TBA"` with no next episode.
    func upcomingText(today: ReleaseDay) -> String {
        guard let nextUpcoming else { return "TBA" }
        let code = nextUpcoming.code.text
        guard let day = nextUpcoming.airDay else { return "\(code) · TBA" }
        let countdown = day.countdown(from: today)
        return countdown.isEmpty ? code : "\(code) · \(countdown)"
    }
}
