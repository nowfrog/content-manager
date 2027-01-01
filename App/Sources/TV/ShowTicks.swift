import Foundation

/// What the screen must do after a status was set by hand.
enum StatusFollowUp: Equatable, Sendable {
    case none
    /// Ask whether to unmark the episodes too; `ShowTicks.clearTicks` does it.
    case askToClearTicks
}

/// The user's ticks on episodes and the status changes they cause (base §5.1).
/// Nothing here saves: the caller saves, or rolls back on failure.
@MainActor
enum ShowTicks {
    /// Ticks or unticks one episode. Ticking one of a Didn't Watch show makes it Watching; ticking
    /// the last aired unwatched episode of an ended Watching show makes it Watched.
    static func setWatched(_ ep: TVEpisode, _ watched: Bool, today: ReleaseDay) {
        ep.watched = watched
        guard watched, let show = ep.show else { return }
        didTick(show, anAiredEpisode: ShowProgress.isAired(ep, today: today), today: today)
    }

    /// Ticks or unticks every aired episode of season `n`, with the same status rules.
    static func setSeason(_ n: Int, of show: CatalogItem, watched: Bool, today: ReleaseDay) {
        let aired = show.episodes.filter { $0.season == n && ShowProgress.isAired($0, today: today) }
        for episode in aired { episode.watched = watched }
        guard watched, !aired.isEmpty else { return }
        didTick(show, anAiredEpisode: true, today: today)
    }

    /// Sets the status by hand. Watched ticks every aired episode; Didn't Watch asks whether to
    /// untick, when there is anything ticked; Watching and Upcoming leave the ticks as they are.
    static func setStatus(_ s: ItemStatus, of show: CatalogItem, today: ReleaseDay) -> StatusFollowUp {
        show.status = s
        switch s {
        case .watched:
            for episode in show.episodes where ShowProgress.isAired(episode, today: today) {
                episode.watched = true
            }
            return .none
        case .didntWatch:
            return show.episodes.contains(where: \.watched) ? .askToClearTicks : .none
        default:
            return .none
        }
    }

    static func clearTicks(of show: CatalogItem) {
        for episode in show.episodes { episode.watched = false }
    }

    private static func didTick(_ show: CatalogItem, anAiredEpisode: Bool, today: ReleaseDay) {
        if show.status == .didntWatch { show.status = .watching }
        if anAiredEpisode, show.status == .watching, show.tvShowStatus == "Ended",
           ShowProgress(show: show, today: today).allAiredWatched {
            show.status = .watched
        }
    }
}
