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
    private let save: @MainActor (ModelContext) throws -> Void

    /// `save` stores the context; tests replace it to make saving fail.
    init(provider: any EpisodeProvider, context: ModelContext, notifier: any LocalNotifier,
         save: @escaping @MainActor (ModelContext) throws -> Void = { try $0.save() }) {
        self.provider = provider
        self.context = context
        self.notifier = notifier
        self.save = save
    }

    /// Fetches the linked show and applies it. Does nothing for a show with no TVmaze id.
    /// A failed fetch (cancellation included) changes nothing. If the result cannot be saved, it
    /// is rolled back, an "online" issue tells the user, and nothing is posted.
    func sync(_ show: CatalogItem, today: ReleaseDay) async throws(ProviderError) {
        guard let id = show.tvmazeID else { return }
        let details = try await provider.show(id: id)
        // The show can have been deleted or relinked while the request was out.
        guard isLive(show), show.tvmazeID == id else { return }
        let notifications = apply(details, to: show, today: today)
        await commit(show, posting: notifications)
    }

    /// Links the show to `tvmazeID`, syncs it and closes its "unmatched" issues. If the fetch
    /// fails, the show stays as it was. Relinking to another show drops the old show's episodes.
    ///
    /// Returns whether the link was stored: false if it could not be saved, or the show was deleted
    /// while the request was out.
    @discardableResult
    func link(_ show: CatalogItem, to tvmazeID: Int, today: ReleaseDay) async throws(ProviderError) -> Bool {
        let details = try await provider.show(id: tvmazeID)
        guard isLive(show) else { return false }
        if let previous = show.tvmazeID, previous != tvmazeID {
            let old = show.episodes
            show.episodes.removeAll()
            for episode in old { context.delete(episode) }
        }
        if show.tvmazeID != tvmazeID {
            // Another show: its first sync again.
            show.tvmazeUpdated = nil
        }
        show.tvmazeID = tvmazeID
        let notifications = apply(details, to: show, today: today)
        return await commit(show, posting: notifications) { try closeUnmatchedIssues(of: show) }
    }

    // MARK: - Applying

    /// Updates the show from `details` and returns the notifications to post.
    private func apply(_ details: ShowDetails, to show: CatalogItem, today: ReleaseDay) -> [LocalNotification] {
        // Never synced: a show TVmaze lists with no episodes yet has its stamp after the first sync.
        let isFirstSync = show.tvmazeUpdated == nil && show.episodes.isEmpty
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

    /// Matches remote episodes to stored ones by TVmaze id, then, for stored episodes that have no
    /// TVmaze id, by season and number, keeping `watched`. Inserts the new ones and deletes the
    /// ones TVmaze no longer lists. Episodes with no number (specials) are skipped.
    private func upsert(_ remote: [RemoteEpisode], into show: CatalogItem) {
        let numbered = remote.compactMap { episode in episode.number.map { (episode, $0) } }
        var byID: [Int: TVEpisode] = [:]
        var byCode: [EpisodeCode: TVEpisode] = [:]
        for episode in show.episodes {
            if let id = episode.tvmazeID, byID[id] == nil { byID[id] = episode }
            // An episode with an id TVmaze no longer lists is gone, whatever its code.
            if episode.tvmazeID == nil, byCode[episode.code] == nil { byCode[episode.code] = episode }
        }

        var used = Set<ObjectIdentifier>()
        func claim(_ episode: TVEpisode?) -> TVEpisode? {
            guard let episode, used.insert(ObjectIdentifier(episode)).inserted else { return nil }
            return episode
        }
        let targets = numbered.map { remote, number in
            claim(byID[remote.id]) ?? claim(byCode[EpisodeCode(season: remote.season, number: number)])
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

    /// The detail of the issue that says a sync could not be stored.
    static let saveFailedDetail = "Couldn't save the episodes from TVmaze."

    /// Runs `changes`, saves, and only then posts `notifications`. On failure everything unsaved is
    /// rolled back and an "online" issue about the show is recorded instead; the next successful
    /// save of the show closes it. Returns whether the changes were saved.
    @discardableResult
    private func commit(_ show: CatalogItem, posting notifications: [LocalNotification],
                        changes: () throws -> Void = {}) async -> Bool {
        do {
            try changes()
            try closeSaveFailures(of: show)
            try save(context)
        } catch {
            Self.log.error("Could not save episodes: \(String(describing: error), privacy: .public)")
            context.rollback()
            recordSaveFailure(of: show)
            return false
        }
        for notification in notifications { await notifier.post(notification) }
        return true
    }

    private func recordSaveFailure(of show: CatalogItem) {
        do {
            if try saveFailureIssues(of: show).isEmpty {
                context.insert(CatalogIssue(kind: "online", title: show.title, detail: Self.saveFailedDetail,
                                            itemID: show.id))
                try save(context)
            }
        } catch {
            // Storage itself is failing: there is nowhere left to record it.
            context.rollback()
            Self.log.fault("Could not record the failed save: \(String(describing: error), privacy: .public)")
        }
    }

    /// A sync that saves resolves the issues of earlier ones that could not.
    private func closeSaveFailures(of show: CatalogItem) throws {
        for issue in try saveFailureIssues(of: show) { context.delete(issue) }
    }

    private func saveFailureIssues(of show: CatalogItem) throws -> [CatalogIssue] {
        let itemID: UUID? = show.id
        let kind = "online"
        let detail = Self.saveFailedDetail
        return try context.fetch(FetchDescriptor<CatalogIssue>(predicate: #Predicate {
            $0.kind == kind && $0.itemID == itemID && $0.detail == detail
        }))
    }

    private func closeUnmatchedIssues(of show: CatalogItem) throws {
        let kind = "unmatched"
        let issues = try context.fetch(FetchDescriptor<CatalogIssue>(predicate: #Predicate { $0.kind == kind }))
        for issue in issues where issue.concerns(show) { context.delete(issue) }
    }

    private func isLive(_ show: CatalogItem) -> Bool {
        !show.isDeleted && show.modelContext != nil
    }
}
