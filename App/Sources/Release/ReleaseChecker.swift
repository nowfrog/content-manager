import Foundation
import OSLog
import SwiftData

/// The local "is it out?" check (§1.2): compares the stored release and air days with today,
/// with no network.
///
/// An Upcoming item moves to its section's released status once its day has come, or, for a TV
/// show, once its first episode has aired. A Watching show that was up to date is told about
/// the episodes that have aired since the last check.
@MainActor
struct ReleaseChecker {
    private static let log = Logger(subsystem: "com.nowfrog.contentmanager", category: "releases")

    /// The day of the last check that was stored, as "yyyy-MM-dd".
    static let lastCheckDayKey = "release.lastCheckDay"
    /// The detail of the issue that says a released item could not be moved.
    static let saveFailedDetail = "Couldn't save that this item is out."

    private let context: ModelContext
    private let notifier: any LocalNotifier
    private let defaults: UserDefaults
    private let save: @MainActor (ModelContext) throws -> Void

    /// `save` stores the context; tests replace it to make saving fail.
    init(context: ModelContext, notifier: any LocalNotifier, defaults: UserDefaults = .standard,
         save: @escaping @MainActor (ModelContext) throws -> Void = { try $0.save() }) {
        self.context = context
        self.notifier = notifier
        self.defaults = defaults
        self.save = save
    }

    /// Returns the number of items moved. Notifications are posted only once the moves are
    /// stored. If they cannot be, everything is rolled back, an "online" issue per item tells
    /// the user, the error is thrown and the next run tries again.
    func run(today: ReleaseDay) async throws -> Int {
        let lastCheck = defaults.string(forKey: Self.lastCheckDayKey).flatMap(ReleaseDay.init(iso:))
        let upcoming = try items(statusRaw: ItemStatus.upcoming.rawValue)
        let released = upcoming.filter { isOut($0, today: today) }
        // The first check has no earlier day to compare with.
        let episodes = try lastCheck.map { try episodeNotifications(since: $0, today: today) } ?? []

        var notifications: [LocalNotification] = []
        for item in released {
            item.status = item.section.releasedStatus
            notifications.append(LocalNotification(
                id: "release.\(item.id.uuidString)", title: "\(item.title) is out",
                body: "Moved to \(item.status.title)."))
        }

        // Taken before the moves can be rolled back.
        let moved = released.map { (id: $0.id, title: $0.title) }
        do {
            // A check that works resolves the issues of earlier ones that did not.
            for issue in try saveFailureIssues() { context.delete(issue) }
            if context.hasChanges { try save(context) }
        } catch {
            Self.log.error("Could not save releases: \(String(describing: error), privacy: .public)")
            context.rollback()
            recordSaveFailure(of: moved)
            throw error
        }
        defaults.set(today.iso, forKey: Self.lastCheckDayKey)

        for notification in notifications + episodes { await notifier.post(notification) }
        return released.count
    }

    private func items(statusRaw: String) throws -> [CatalogItem] {
        try context.fetch(FetchDescriptor<CatalogItem>(
            predicate: #Predicate { $0.statusRaw == statusRaw },
            sortBy: [SortDescriptor(\.title)]))
    }

    /// An item with only a year, or TBA, is never out by itself.
    private func isOut(_ item: CatalogItem, today: ReleaseDay) -> Bool {
        if let day = item.releaseDay, day <= today { return true }
        return item.section == .tvShows && item.episodes.contains {
            $0.season == 1 && $0.number == 1 && ShowProgress.isAired($0, today: today)
        }
    }

    /// One notification, about the newest episode, for each Watching show that was up to date
    /// on `lastCheck` and has had episodes air after it, up to `today`.
    private func episodeNotifications(since lastCheck: ReleaseDay, today: ReleaseDay) throws -> [LocalNotification] {
        try items(statusRaw: ItemStatus.watching.rawValue).compactMap { show in
            guard show.section == .tvShows, ShowProgress(show: show, today: lastCheck).group == .upToDate else {
                return nil
            }
            let new = show.episodes.filter { episode in
                guard !episode.watched, let day = episode.airDay else { return false }
                return day > lastCheck && day <= today
            }
            guard let newest = new.map(\.code).max() else { return nil }
            return LocalNotification(id: "episode.\(show.id.uuidString).\(newest.text)", title: show.title,
                                     body: "\(newest.text) is out.")
        }
    }

    private func saveFailureIssues() throws -> [CatalogIssue] {
        let kind = "online"
        let detail = Self.saveFailedDetail
        return try context.fetch(FetchDescriptor<CatalogIssue>(predicate: #Predicate {
            $0.kind == kind && $0.detail == detail
        }))
    }

    private func recordSaveFailure(of items: [(id: UUID, title: String)]) {
        do {
            let known = Set(try saveFailureIssues().compactMap(\.itemID))
            for item in items where !known.contains(item.id) {
                context.insert(CatalogIssue(kind: "online", title: item.title, detail: Self.saveFailedDetail,
                                            itemID: item.id))
            }
            if context.hasChanges { try save(context) }
        } catch {
            // Storage itself is failing: there is nowhere left to record it.
            context.rollback()
            Self.log.fault("Could not record the failed save: \(String(describing: error), privacy: .public)")
        }
    }
}
