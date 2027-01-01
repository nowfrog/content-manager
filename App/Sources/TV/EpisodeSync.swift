import Foundation
import OSLog
import SwiftData

/// Brings a show's episodes and info from TVmaze into the catalog (§4.1), and makes the automatic
/// status changes and notifications that follow (§4.4).
///
/// It writes only episodes, the show info (`tvShowStatus`, `tvRuntime`, `tvNetwork`,
/// `tvmazeUpdated`), the release day, and the year of an Upcoming show: never the title, the
/// cover or a field entered by hand.
@MainActor
struct EpisodeSync {
    private static let log = Logger(subsystem: "com.nowfrog.contentmanager", category: "episodes")

    private let provider: any EpisodeProvider
    private let context: ModelContext
    private let notifier: any LocalNotifier

    init(provider: any EpisodeProvider, context: ModelContext, notifier: any LocalNotifier) {
        self.provider = provider
        self.context = context
        self.notifier = notifier
    }

    /// Fetches the linked show and applies it. Does nothing for a show with no TVmaze id.
    /// A failed fetch (cancellation included) changes nothing.
    func sync(_ show: CatalogItem, today: ReleaseDay) async throws(ProviderError) {
        guard let id = show.tvmazeID else { return }
        let details = try await provider.show(id: id)
        // The show can have been deleted or relinked while the request was out.
        guard isLive(show), show.tvmazeID == id else { return }
        let notifications = apply(details, to: show, today: today)
        save()
        for notification in notifications { await notifier.post(notification) }
    }

    /// Links the show to `tvmazeID`, syncs it and closes its "unmatched" issues. If the fetch
    /// fails, the show stays as it was. Relinking to another show drops the old show's episodes.
    func link(_ show: CatalogItem, to tvmazeID: Int, today: ReleaseDay) async throws(ProviderError) {
        let details = try await provider.show(id: tvmazeID)
        guard isLive(show) else { return }
        if let previous = show.tvmazeID, previous != tvmazeID {
            let old = show.episodes
            show.episodes.removeAll()
            for episode in old { context.delete(episode) }
        }
        show.tvmazeID = tvmazeID
        let notifications = apply(details, to: show, today: today)
        closeUnmatchedIssues(of: show)
        save()
        for notification in notifications { await notifier.post(notification) }
    }

    // MARK: - Applying

    /// Updates the show from `details` and returns the notifications to post.
    private func apply(_ details: ShowDetails, to show: CatalogItem, today: ReleaseDay) -> [LocalNotification] {
        let isFirstSync = show.episodes.isEmpty
        let before = ShowProgress(show: show, today: today)
        let topSeasonBefore = show.episodes.map(\.season).max()

        upsert(details.episodes, into: show)
        show.tvShowStatus = details.status
        show.tvRuntime = details.runtime
        show.tvNetwork = details.network
        show.tvmazeUpdated = details.updated
        applyPremiere(details.premiered, to: show)
        if isFirstSync { applyImportedTicks(to: show, today: today) }

        return automaticChanges(
            show, before: isFirstSync ? nil : before, topSeasonBefore: topSeasonBefore, today: today)
    }

    /// Matches remote episodes to stored ones by TVmaze id, then by season and number, keeping
    /// `watched`. Inserts the new ones and deletes the ones TVmaze no longer lists. Episodes with
    /// no number (specials) are skipped.
    private func upsert(_ remote: [RemoteEpisode], into show: CatalogItem) {
        let numbered = remote.compactMap { episode in episode.number.map { (episode, $0) } }
        var byID: [Int: TVEpisode] = [:]
        var byCode: [EpisodeCode: TVEpisode] = [:]
        for episode in show.episodes {
            if let id = episode.tvmazeID, byID[id] == nil { byID[id] = episode }
            if byCode[episode.code] == nil { byCode[episode.code] = episode }
        }

        var used = Set<ObjectIdentifier>()
        func claim(_ episode: TVEpisode?) -> TVEpisode? {
            guard let episode, used.insert(ObjectIdentifier(episode)).inserted else { return nil }
            return episode
        }
        // Ids first, so a code fallback never takes an episode another remote one has by id.
        var targets = numbered.map { remote, _ in claim(byID[remote.id]) }
        for (index, (remote, number)) in numbered.enumerated() where targets[index] == nil {
            targets[index] = claim(byCode[EpisodeCode(season: remote.season, number: number)])
        }

        let gone = show.episodes.filter { !used.contains(ObjectIdentifier($0)) }
        show.episodes.removeAll { !used.contains(ObjectIdentifier($0)) }
        for episode in gone { context.delete(episode) }

        for (index, (remote, number)) in numbered.enumerated() {
            let episode: TVEpisode
            if let target = targets[index] {
                episode = target
            } else {
                episode = TVEpisode(season: remote.season, number: number, title: remote.name)
                context.insert(episode)
                show.episodes.append(episode)
            }
            episode.tvmazeID = remote.id
            episode.season = remote.season
            episode.number = number
            episode.title = remote.name
            episode.airDateISO = remote.airDay?.iso
        }
    }

    /// The premiere is the release day of a TV item that has none. An Upcoming show follows it,
    /// year included, since its day and year come from online (§1.2).
    private func applyPremiere(_ premiered: ReleaseDay?, to show: CatalogItem) {
        guard show.section == .tvShows, let premiered else { return }
        if show.status == .upcoming {
            show.releaseDay = premiered
            show.year = .year(premiered.year)
        } else if show.releaseDay == nil {
            show.releaseDay = premiered
        }
    }

    /// The first download of an imported show: ticks what the old catalog said was watched.
    private func applyImportedTicks(to show: CatalogItem, today: ReleaseDay) {
        if show.tvAllAiredWatched || show.status == .watched {
            for episode in show.episodes where ShowProgress.isAired(episode, today: today) {
                episode.watched = true
            }
        } else if let next = show.tvNextEpisode.flatMap(EpisodeCode.init) {
            for episode in show.episodes where episode.code < next {
                episode.watched = true
            }
        }
    }

    /// §4.4. `before` is nil on the first sync, which posts no episode or season notifications.
    private func automaticChanges(_ show: CatalogItem, before: ShowProgress?, topSeasonBefore: Int?,
                                  today: ReleaseDay) -> [LocalNotification] {
        let after = ShowProgress(show: show, today: today)
        let itemID = show.id.uuidString
        switch show.status {
        case .upcoming:
            let first = show.episodes.min { $0.code < $1.code }
            guard let first, ShowProgress.isAired(first, today: today) else { return [] }
            show.status = .didntWatch
            return [LocalNotification(id: "release.\(itemID)", title: "\(show.title) is out",
                                      body: "Moved to \(ItemStatus.didntWatch.title).")]
        case .watching:
            if show.tvShowStatus == "Ended", after.latestAired != nil, after.allAiredWatched {
                show.status = .watched
                return []
            }
            guard let before, before.allAiredWatched, !after.allAiredWatched,
                  let newest = after.latestAired else { return [] }
            let code = newest.code.text
            return [LocalNotification(id: "episode.\(itemID).\(code)", title: show.title, body: "\(code) is out.")]
        case .watched:
            guard before != nil, let old = topSeasonBefore, let top = after.seasons.last?.number, top > old else {
                return []
            }
            return [LocalNotification(id: "season.\(itemID).\(top)", title: show.title,
                                      body: "Season \(top) was added.")]
        default:
            return []
        }
    }

    // MARK: - Storing

    private func closeUnmatchedIssues(of show: CatalogItem) {
        let kind = "unmatched"
        do {
            let issues = try context.fetch(FetchDescriptor<CatalogIssue>(predicate: #Predicate { $0.kind == kind }))
            for issue in issues where issue.concerns(show) { context.delete(issue) }
        } catch {
            Self.log.error("Could not read issues: \(String(describing: error), privacy: .public)")
        }
    }

    private func isLive(_ show: CatalogItem) -> Bool {
        !show.isDeleted && show.modelContext != nil
    }

    private func save() {
        do {
            try context.save()
        } catch {
            // The changes stay in the context, and its autosave tries again.
            Self.log.error("Could not save episodes: \(String(describing: error), privacy: .public)")
        }
    }
}
