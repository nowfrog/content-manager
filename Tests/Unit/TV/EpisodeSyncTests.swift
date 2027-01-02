import Foundation
import SwiftData
import Testing
@testable import ContentManager

@MainActor @Suite struct EpisodeSyncTests {
    let container: ModelContainer
    let context: ModelContext
    let provider = FakeEpisodeProvider()
    let notifier = RecordingNotifier()

    init() throws {
        container = try CatalogStore.makeContainer(inMemory: true)
        context = ModelContext(container)
    }

    private var sync: EpisodeSync {
        EpisodeSync(provider: provider, context: context, notifier: notifier)
    }

    /// `count` episodes of season 1: the first `aired` aired before `tvToday`, the rest later.
    private func seasonOne(_ count: Int, aired: Int) -> [RemoteEpisode] {
        (1...count).map { n in
            remoteEp(1, n, n <= aired ? "2026-12-\(String(format: "%02d", n))" : "2027-01-\(String(format: "%02d", n))")
        }
    }

    // MARK: First sync

    @Test func firstSyncAppliesImportedNextEpisode() async throws {
        let show = makeShow(context)
        show.tvNextEpisode = "S01E03"
        provider.set(showDetails(episodes: seasonOne(7, aired: 5)))

        try await sync.sync(show, today: tvToday)

        #expect(show.episodes.count == 7)
        #expect(watchedCodes(show) == ["S01E01", "S01E02"])
        #expect(await notifier.posted.isEmpty)
    }

    @Test func firstSyncWithAllAiredWatchedTicksEveryAired() async throws {
        let show = makeShow(context)
        show.tvAllAiredWatched = true
        provider.set(showDetails(episodes: seasonOne(4, aired: 3)))

        try await sync.sync(show, today: tvToday)

        #expect(watchedCodes(show) == ["S01E01", "S01E02", "S01E03"])
        #expect(show.status == .watching)
        #expect(await notifier.posted.isEmpty)
    }

    @Test func firstSyncOfAWatchedShowTicksEveryAired() async throws {
        let show = makeShow(context, status: .watched)
        provider.set(showDetails(episodes: seasonOne(3, aired: 2)))

        try await sync.sync(show, today: tvToday)

        #expect(watchedCodes(show) == ["S01E01", "S01E02"])
        #expect(await notifier.posted.isEmpty)
    }

    @Test func firstSyncWithNothingImportedTicksNothing() async throws {
        let show = makeShow(context, status: .didntWatch)
        provider.set(showDetails(episodes: seasonOne(3, aired: 3)))

        try await sync.sync(show, today: tvToday)

        #expect(show.episodes.count == 3)
        #expect(watchedCodes(show).isEmpty)
    }

    // MARK: Upsert

    @Test func syncKeepsTicksAndUpdatesTitlesAndDates() async throws {
        let show = makeShow(context)
        provider.set(showDetails(status: "Running", updated: 1, episodes: seasonOne(3, aired: 2)))
        try await sync.sync(show, today: tvToday)
        try ShowTicks.setWatched(#require(findEpisode(show, "S01E01")), true, today: tvToday)
        // An episode stored without a TVmaze id is matched by its code.
        let local = TVEpisode(season: 2, number: 1, title: "Old", watched: true)
        context.insert(local)
        show.episodes.append(local)

        provider.set(ShowDetails(
            id: 100, name: "Sample Show", premiered: ReleaseDay(iso: "2026-12-01"), status: "Ended",
            runtime: 30, network: "Other Network", updated: 2,
            episodes: [
                remoteEp(1, 1, "2026-12-01", name: "Pilot"),
                remoteEp(1, 2, "2026-12-09", name: "Second"),
                remoteEp(1, 3, nil, name: "Third"),
                remoteEp(2, 1, "2027-02-01", name: "New Season"),
            ]))
        try await sync.sync(show, today: tvToday)

        #expect(show.episodes.count == 4)
        let pilot = try #require(findEpisode(show, "S01E01"))
        #expect(pilot.title == "Pilot")
        #expect(pilot.watched)
        #expect(pilot.tvmazeID == 1001)
        #expect(findEpisode(show, "S01E02")?.airDateISO == "2026-12-09")
        #expect(findEpisode(show, "S01E03")?.airDateISO == nil)
        let matched = try #require(findEpisode(show, "S02E01"))
        #expect(matched === local)
        #expect(matched.title == "New Season")
        #expect(matched.tvmazeID == 2001)
        #expect(matched.watched)
        #expect(watchedCodes(show) == ["S01E01", "S02E01"])
        #expect(show.tvShowStatus == "Ended")
        #expect(show.tvRuntime == 30)
        #expect(show.tvNetwork == "Other Network")
        #expect(show.tvmazeUpdated == 2)
    }

    @Test func syncMatchesByTVmazeIDWhenTheCodeChanges() async throws {
        let show = makeShow(context)
        provider.set(showDetails(episodes: [remoteEp(1, 1, "2026-12-01", id: 7), remoteEp(1, 2, "2026-12-08", id: 8)]))
        try await sync.sync(show, today: tvToday)
        try ShowTicks.setWatched(#require(findEpisode(show, "S01E02")), true, today: tvToday)

        // TVmaze renumbered episode 8 to S01E03 and added a new S01E02.
        provider.set(showDetails(episodes: [
            remoteEp(1, 1, "2026-12-01", id: 7), remoteEp(1, 2, "2026-12-05", id: 9), remoteEp(1, 3, "2026-12-08", id: 8),
        ]))
        try await sync.sync(show, today: tvToday)

        #expect(show.episodes.count == 3)
        #expect(findEpisode(show, "S01E03")?.tvmazeID == 8)
        #expect(watchedCodes(show) == ["S01E03"])
    }

    @Test func codeFallbackSkipsEpisodesWithAnotherTVmazeID() async throws {
        let show = makeShow(context)
        provider.set(showDetails(episodes: [remoteEp(1, 1, "2026-12-01", id: 7), remoteEp(1, 2, "2026-12-08", id: 8)]))
        try await sync.sync(show, today: tvToday)
        try ShowTicks.setWatched(#require(findEpisode(show, "S01E02")), true, today: tvToday)

        // TVmaze replaced episode 8 with a new episode 9 at the same code: the tick does not move.
        provider.set(showDetails(episodes: [remoteEp(1, 1, "2026-12-01", id: 7), remoteEp(1, 2, "2026-12-08", id: 9)]))
        try await sync.sync(show, today: tvToday)

        #expect(show.episodes.count == 2)
        #expect(findEpisode(show, "S01E02")?.tvmazeID == 9)
        #expect(watchedCodes(show).isEmpty)
    }

    @Test func syncRemovesEpisodesTVmazeNoLongerHas() async throws {
        let show = makeShow(context)
        provider.set(showDetails(episodes: seasonOne(3, aired: 3)))
        try await sync.sync(show, today: tvToday)

        provider.set(showDetails(episodes: Array(seasonOne(3, aired: 3).prefix(2))))
        try await sync.sync(show, today: tvToday)

        #expect(show.episodes.map(\.code.text).sorted() == ["S01E01", "S01E02"])
        #expect(try context.fetchCount(FetchDescriptor<TVEpisode>()) == 2)
    }

    @Test func syncSkipsEpisodesWithoutNumber() async throws {
        let show = makeShow(context)
        provider.set(showDetails(episodes: [remoteEp(1, 1, "2026-12-01"), remoteEp(1, nil, "2026-12-02")]))
        try await sync.sync(show, today: tvToday)
        #expect(show.episodes.map(\.code.text) == ["S01E01"])
    }

    @Test func syncNeverChangesTitleCoverOrManualFields() async throws {
        let show = makeShow(context, title: "My Title")
        show.coverFileName = "cover.jpg"
        show.year = .year(2020)
        show.notes = "Some notes"
        show.directors = ["Example Director"]
        show.actors = ["Example Actor"]
        provider.set(showDetails(name: "Another Name", premiered: "2019-05-01", episodes: seasonOne(2, aired: 2)))

        try await sync.sync(show, today: tvToday)

        #expect(show.title == "My Title")
        #expect(show.coverFileName == "cover.jpg")
        #expect(show.year == .year(2020))
        #expect(show.notes == "Some notes")
        #expect(show.directors == ["Example Director"])
        #expect(show.actors == ["Example Actor"])
        #expect(show.status == .watching)
        // A TV item with no release day gets the premiere.
        #expect(show.releaseDay == ReleaseDay(iso: "2019-05-01"))

        // A day it already has stays.
        provider.set(showDetails(name: "Another Name", premiered: "2018-01-01", episodes: seasonOne(2, aired: 2)))
        try await sync.sync(show, today: tvToday)
        #expect(show.releaseDay == ReleaseDay(iso: "2019-05-01"))
        #expect(show.year == .year(2020))
    }

    @Test func upcomingShowGetsThePremiereDayAndYear() async throws {
        let show = makeShow(context, status: .upcoming)
        show.year = .tba
        provider.set(showDetails(premiered: "2027-03-17", episodes: [remoteEp(1, 1, "2027-03-17")]))

        try await sync.sync(show, today: tvToday)

        #expect(show.releaseDay == ReleaseDay(iso: "2027-03-17"))
        #expect(show.year == .year(2027))
        #expect(show.status == .upcoming)
        #expect(await notifier.posted.isEmpty)
    }

    @Test func unlinkedShowIsNotFetched() async throws {
        let show = makeShow(context, linked: false)
        try await sync.sync(show, today: tvToday)
        #expect(provider.fetchedIDs.isEmpty)
        #expect(show.episodes.isEmpty)
    }

    @Test func aFailedFetchChangesNothing() async throws {
        let show = makeShow(context, episodes: makeSeason(1, count: 2, aired: 2, watched: 1))
        provider.fail(with: .offline)
        let sync = self.sync
        await #expect(throws: ProviderError.offline) {
            try await sync.sync(show, today: tvToday)
        }
        #expect(show.episodes.count == 2)
        #expect(watchedCodes(show) == ["S01E01"])
    }

    // MARK: Automatic changes

    @Test func upcomingShowWhoseFirstEpisodeAiredBecomesDidntWatchAndNotifies() async throws {
        let show = makeShow(context, status: .upcoming)
        provider.set(showDetails(episodes: [remoteEp(1, 1, "2027-01-10"), remoteEp(1, 2, "2027-01-17")]))
        try await sync.sync(show, today: tvToday)
        #expect(show.status == .upcoming)
        #expect(await notifier.posted.isEmpty)

        // The premiere moved to today.
        provider.set(showDetails(episodes: [remoteEp(1, 1, "2026-12-31"), remoteEp(1, 2, "2027-01-07")]))
        try await sync.sync(show, today: tvToday)

        #expect(show.status == .didntWatch)
        #expect(await notifier.posted == [
            LocalNotification(id: "release.\(show.id.uuidString)", title: "Sample Show is out",
                              body: "Moved to Didn't Watch."),
        ])
    }

    @Test func watchingEndedShowFullyWatchedBecomesWatched() async throws {
        let show = makeShow(context)
        show.tvAllAiredWatched = true
        provider.set(showDetails(status: "Running", episodes: seasonOne(3, aired: 3)))
        try await sync.sync(show, today: tvToday)
        #expect(show.status == .watching)

        provider.set(showDetails(status: "Ended", episodes: seasonOne(3, aired: 3)))
        try await sync.sync(show, today: tvToday)

        #expect(show.status == .watched)
        #expect(await notifier.posted.isEmpty)
    }

    @Test func endedShowWithUnwatchedEpisodesStaysWatching() async throws {
        let show = makeShow(context)
        show.tvNextEpisode = "S01E03"
        provider.set(showDetails(status: "Ended", episodes: seasonOne(3, aired: 3)))
        try await sync.sync(show, today: tvToday)
        #expect(show.status == .watching)
    }

    @Test func watchedShowWithNewSeasonStaysWatchedAndNotifies() async throws {
        let show = makeShow(context, status: .watched)
        provider.set(showDetails(episodes: seasonOne(2, aired: 2)))
        try await sync.sync(show, today: tvToday)
        #expect(await notifier.posted.isEmpty)

        provider.set(showDetails(episodes: seasonOne(2, aired: 2) + [remoteEp(2, 1, "2027-03-17")]))
        try await sync.sync(show, today: tvToday)

        #expect(show.status == .watched)
        #expect(await notifier.posted == [
            LocalNotification(id: "season.\(show.id.uuidString).2", title: "Sample Show", body: "Season 2 was added."),
        ])

        // The same season again posts nothing more.
        try await sync.sync(show, today: tvToday)
        #expect(await notifier.posted.count == 1)
    }

    @Test func upToDateShowWithNewAiredEpisodeNotifies() async throws {
        let show = makeShow(context)
        show.tvAllAiredWatched = true
        provider.set(showDetails(episodes: seasonOne(2, aired: 2)))
        try await sync.sync(show, today: tvToday)
        #expect(ShowProgress(show: show, today: tvToday).group == .upToDate)
        #expect(await notifier.posted.isEmpty)

        provider.set(showDetails(episodes: seasonOne(2, aired: 2)
            + [remoteEp(1, 3, "2026-12-30"), remoteEp(1, 4, "2026-12-31"), remoteEp(1, 5, "2027-01-07")]))
        try await sync.sync(show, today: tvToday)

        #expect(show.status == .watching)
        #expect(await notifier.posted == [
            LocalNotification(id: "episode.\(show.id.uuidString).S01E04", title: "Sample Show", body: "S01E04 is out."),
        ])

        // Still behind: no second notification for the same episodes.
        try await sync.sync(show, today: tvToday)
        #expect(await notifier.posted.count == 1)
    }

    @Test func showAnnouncedWithNoEpisodesNotifiesWhenTheFirstAirs() async throws {
        let show = makeShow(context)
        provider.set(showDetails(episodes: []))
        try await sync.sync(show, today: tvToday)
        #expect(show.episodes.isEmpty)
        #expect(await notifier.posted.isEmpty)

        provider.set(showDetails(episodes: [remoteEp(1, 1, "2026-12-31"), remoteEp(1, 2, "2027-01-07")]))
        try await sync.sync(show, today: tvToday)

        #expect(await notifier.posted == [
            LocalNotification(id: "episode.\(show.id.uuidString).S01E01", title: "Sample Show", body: "S01E01 is out."),
        ])
    }

    @Test func aFailedSaveRollsBackRecordsAnIssueAndPostsNothing() async throws {
        let show = makeShow(context, status: .upcoming)
        try context.save()
        provider.set(showDetails(episodes: [remoteEp(1, 1, "2026-12-30")]))
        let saves = SaveCounter()
        let failingOnce = EpisodeSync(provider: provider, context: context, notifier: notifier, save: { context in
            saves.count += 1
            if saves.count == 1 { throw CocoaError(.fileWriteOutOfSpace) }
            try context.save()
        })

        try await failingOnce.sync(show, today: tvToday)

        #expect(await notifier.posted.isEmpty)
        // The store has the show as it was, plus the issue.
        let stored = ModelContext(container)
        let storedShow = try #require(try stored.fetch(FetchDescriptor<CatalogItem>()).first)
        #expect(storedShow.status == .upcoming)
        #expect(storedShow.episodes.isEmpty)
        #expect(try stored.fetchCount(FetchDescriptor<TVEpisode>()) == 0)
        let issues = try stored.fetch(FetchDescriptor<CatalogIssue>())
        #expect(issues.count == 1)
        #expect(issues.first?.kind == "online")
        #expect(issues.first?.itemID == show.id)
        #expect(issues.first?.title == "Sample Show")
        #expect(issues.first?.detail == EpisodeSync.saveFailedDetail)

        // The next sync that saves moves the show, notifies and closes the issue.
        try await sync.sync(show, today: tvToday)
        #expect(show.status == .didntWatch)
        #expect(await notifier.posted.count == 1)
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<CatalogIssue>()) == 0)
    }

    @Test func notificationsOffPostsNothingButStatusStillMoves() async throws {
        let show = makeShow(context, status: .upcoming)
        provider.set(showDetails(episodes: [remoteEp(1, 1, "2026-12-30")]))
        let gated = GatedNotifier(base: notifier, isEnabled: { false })

        try await EpisodeSync(provider: provider, context: context, notifier: gated).sync(show, today: tvToday)

        #expect(show.status == .didntWatch)
        #expect(await notifier.posted.isEmpty)
    }

    @Test func gatedNotifierPassesThroughWhenOn() async {
        let note = LocalNotification(id: "release.x", title: "Sample Show is out", body: "Moved to Didn't Watch.")
        await GatedNotifier(base: notifier, isEnabled: { true }).post(note)
        #expect(await notifier.posted == [note])
    }

    @Test func preferenceDefaultsToOn() throws {
        let suite = "EpisodeSyncTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(NotificationPreferences.isEnabled(defaults))
        defaults.set(false, forKey: NotificationPreferences.key)
        #expect(!NotificationPreferences.isEnabled(defaults))
        #expect(NotificationPreferences.key == "settings.releaseNotifications")
    }

    // MARK: Link

    @Test func linkSetsIDSyncsAndClosesUnmatchedIssue() async throws {
        let show = makeShow(context, linked: false)
        show.tvNextEpisode = "S01E02"
        let unmatched = CatalogIssue(kind: "unmatched", title: "sample show", detail: "Not found on TVmaze")
        let imported = CatalogIssue(kind: "import", title: "Sample Show", detail: "Cover missing")
        let other = CatalogIssue(kind: "unmatched", title: "Other Show", detail: "Not found on TVmaze")
        context.insert(unmatched)
        context.insert(imported)
        context.insert(other)
        try context.save()
        provider.set(showDetails(id: 42, episodes: seasonOne(3, aired: 3)))

        let linked = try await sync.link(show, to: 42, today: tvToday)

        #expect(linked)
        #expect(show.tvmazeID == 42)
        #expect(show.episodes.count == 3)
        #expect(watchedCodes(show) == ["S01E01"])
        let left = try context.fetch(FetchDescriptor<CatalogIssue>()).map(\.title).sorted()
        #expect(left == ["Other Show", "Sample Show"])
        #expect(try context.fetch(FetchDescriptor<CatalogIssue>()).first { $0.kind == "import" } != nil)
    }

    @Test func aFailedLinkLeavesTheShowAsItWas() async throws {
        let show = makeShow(context, linked: false)
        context.insert(CatalogIssue(kind: "unmatched", title: "Sample Show", detail: "Not found on TVmaze"))
        provider.fail(with: .offline)
        let sync = self.sync
        await #expect(throws: ProviderError.offline) {
            try await sync.link(show, to: 42, today: tvToday)
        }
        #expect(show.tvmazeID == nil)
        #expect(try context.fetch(FetchDescriptor<CatalogIssue>()).map(\.kind) == ["unmatched"])
    }

    @Test func linkReportsFailureWhenNothingCanBeSaved() async throws {
        let show = makeShow(context, linked: false)
        try context.save()
        provider.set(showDetails(id: 42, episodes: seasonOne(2, aired: 2)))
        // The issue about the failure cannot be saved either.
        let failing = EpisodeSync(provider: provider, context: context, notifier: notifier, save: { _ in
            throw CocoaError(.fileWriteOutOfSpace)
        })

        let linked = try await failing.link(show, to: 42, today: tvToday)

        #expect(!linked)
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<TVEpisode>()) == 0)
    }

    @Test func relinkingToAnotherShowReplacesItsEpisodes() async throws {
        let show = makeShow(context)
        provider.set(showDetails(episodes: seasonOne(2, aired: 2)))
        try await sync.sync(show, today: tvToday)
        ShowTicks.setSeason(1, of: show, watched: true, today: tvToday)

        provider.set(showDetails(id: 42, episodes: [remoteEp(1, 1, "2026-12-01", id: 90)]))
        try await sync.link(show, to: 42, today: tvToday)

        #expect(show.episodes.map(\.tvmazeID) == [90])
        #expect(watchedCodes(show).isEmpty)
    }
}

/// How many times a test's save ran.
@MainActor private final class SaveCounter {
    var count = 0
}
