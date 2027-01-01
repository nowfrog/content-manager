import Foundation
import SwiftData
@testable import ContentManager

/// The fixed day the TV tests run on.
let tvToday = ReleaseDay(iso: "2026-12-31")!

/// One local episode: season, number, air day ("yyyy-MM-dd" or nil) and whether it is watched.
struct Ep {
    var season = 1
    var number: Int
    var air: String?
    var watched = false
}

/// `count` episodes of `season`, numbered from 1: the first `aired` aired in 2026, the rest
/// have no date, and the first `watched` are watched.
func makeSeason(_ season: Int, count: Int, aired: Int, watched: Int = 0) -> [Ep] {
    (1...count).map { n in
        Ep(season: season, number: n, air: n <= aired ? "2026-06-\(String(format: "%02d", min(n, 28)))" : nil,
           watched: n <= watched)
    }
}

/// A TV show in `context`, linked to TVmaze unless `linked` is false.
@MainActor
func makeShow(_ context: ModelContext, title: String = "Sample Show", status: ItemStatus = .watching,
              linked: Bool = true, showStatus: String? = "Running", episodes: [Ep] = []) -> CatalogItem {
    let show = CatalogItem(section: .tvShows, title: title)
    show.status = status
    show.tvShowStatus = showStatus
    if linked { show.tvmazeID = 100 }
    context.insert(show)
    for ep in episodes {
        let episode = TVEpisode(season: ep.season, number: ep.number, title: "Episode \(ep.number)",
                                airDateISO: ep.air, watched: ep.watched)
        context.insert(episode)
        show.episodes.append(episode)
    }
    return show
}

@MainActor
func findEpisode(_ show: CatalogItem, _ code: String) -> TVEpisode? {
    let code = EpisodeCode(code)
    return show.episodes.first { $0.code == code }
}

@MainActor
func watchedCodes(_ show: CatalogItem) -> [String] {
    show.episodes.filter(\.watched).map(\.code).sorted().map(\.text)
}

/// A remote episode whose TVmaze id is derived from its code.
func remoteEp(_ season: Int, _ number: Int?, _ air: String?, name: String? = nil, id: Int? = nil) -> RemoteEpisode {
    RemoteEpisode(id: id ?? season * 1000 + (number ?? 999), season: season, number: number,
                  name: name ?? "Episode \(number.map(String.init) ?? "special")",
                  airDay: air.flatMap(ReleaseDay.init(iso:)))
}

func showDetails(id: Int = 100, name: String = "Sample Show", premiered: String? = "2026-01-05",
             status: String? = "Running", updated: Int? = 1_700_000_000,
             episodes: [RemoteEpisode]) -> ShowDetails {
    ShowDetails(id: id, name: name, premiered: premiered.flatMap(ReleaseDay.init(iso:)), status: status,
                runtime: 45, network: "Example Network", updated: updated, episodes: episodes)
}
