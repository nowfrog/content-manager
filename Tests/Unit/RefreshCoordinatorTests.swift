import Foundation
import SwiftData
import Synchronization
import Testing
@testable import ContentManager

/// Release info kept in memory instead of TMDB and IGDB. An id it does not have answers nil.
private final class FakeReleaseProvider: ReleaseInfoProvider {
    private struct State {
        var infos: [Int: ReleaseInfo] = [:]
        var error: ProviderError?
        var asked: [Int] = []
    }

    private let state = Mutex(State())

    func set(_ info: ReleaseInfo, for id: Int) {
        state.withLock { $0.infos[id] = info }
    }

    func fail(with error: ProviderError?) {
        state.withLock { $0.error = error }
    }

    /// The online ids asked about, in order.
    var asked: [Int] {
        state.withLock { $0.asked }
    }

    func releaseInfo(section: CatalogSection, ids: OnlineIDs) async throws(ProviderError) -> ReleaseInfo? {
        let id = ids.tmdb ?? ids.igdb ?? 0
        let result: Result<ReleaseInfo?, ProviderError> = state.withLock { state in
            state.asked.append(id)
            if let error = state.error { return .failure(error) }
            return .success(state.infos[id])
        }
        return try result.get()
    }
}

/// The time the coordinator reads, moved by the tests.
private final class Clock {
    var now = Date(timeIntervalSince1970: 1_800_000_000)
    func advance(hours: Double) { now += hours * 3600 }
}

/// The pauses the coordinator asks for. They end at once, unless `hang` holds them until cancelled.
private final class Pauses: Sendable {
    private struct State {
        var taken: [Duration] = []
        var hangs = false
    }

    private let state = Mutex(State())

    var taken: [Duration] {
        state.withLock { $0.taken }
    }

    func hang(_ hangs: Bool) {
        state.withLock { $0.hangs = hangs }
    }

    func take(_ duration: Duration) async throws {
        let hangs = state.withLock { state in
            state.taken.append(duration)
            return state.hangs
        }
        if hangs { try await Task.sleep(for: .seconds(60)) }
    }
}

@MainActor
struct RefreshCoordinatorTests {
    private let container: ModelContainer
    private let defaults: UserDefaults
    private let notifier = RecordingNotifier()
    private let episodes = FakeEpisodeProvider()
    private let releases = FakeReleaseProvider()
    private let clock = Clock()
    private let pauses = Pauses()

    private var context: ModelContext { container.mainContext }

    init() throws {
        container = try CatalogStore.makeContainer(inMemory: true)
        defaults = try #require(UserDefaults(suiteName: "RefreshCoordinatorTests.\(UUID().uuidString)"))
    }

    private func coordinator() -> RefreshCoordinator {
        RefreshCoordinator(container: container, episodes: episodes, releases: releases, notifier: notifier,
                           defaults: defaults, now: { [clock] in clock.now }, today: { tvToday },
                           pause: { [pauses] in try await pauses.take($0) })
    }

    /// A linked show that was never downloaded; TVmaze has one episode for it.
    @discardableResult
    private func newShow(_ id: Int) -> CatalogItem {
        let show = makeShow(context, title: "Sample Show \(id)")
        show.tvmazeID = id
        episodes.set(showDetails(id: id, episodes: [remoteEp(1, 1, "2026-06-01")]))
        return show
    }

    private var lastNetwork: Date? {
        defaults.object(forKey: "refresh.lastNetwork") as? Date
    }

    private func ranBefore(hours: Double) {
        defaults.set(clock.now.addingTimeInterval(-hours * 3600), forKey: "refresh.lastNetwork")
    }

    private func upcoming(_ section: CatalogSection, _ title: String, day: String? = nil,
                          tmdb: Int? = nil, igdb: Int? = nil) -> CatalogItem {
        let item = CatalogItem(section: section, title: title)
        item.status = .upcoming
        item.year = .tba
        item.releaseDay = day.flatMap(ReleaseDay.init(iso:))
        item.tmdbID = tmdb
        item.igdbID = igdb
        context.insert(item)
        return item
    }

    /// A linked show whose episodes were downloaded when TVmaze stamped it `stamp`.
    private func syncedShow(_ id: Int, status: String = "Running", stamp: Int = 10) -> CatalogItem {
        let show = makeShow(context, title: "Sample Show \(id)", showStatus: status,
                            episodes: [Ep(number: 1, air: "2026-06-01")])
        show.tvmazeID = id
        show.tvmazeUpdated = stamp
        episodes.set(showDetails(id: id, status: status, updated: stamp + 10,
                                 episodes: [remoteEp(1, 1, "2026-06-01")]))
        return show
    }

    private func issues() throws -> [CatalogIssue] {
        try context.fetch(FetchDescriptor<CatalogIssue>())
    }

    @Test func localCheckRunsEveryTimeNetworkOncePerDay() async throws {
        let first = upcoming(.movies, "Example Movie", day: "2026-12-31")
        _ = upcoming(.movies, "Later Movie", tmdb: 7)
        _ = syncedShow(100)
        let coordinator = coordinator()

        await coordinator.run()
        #expect(first.status == .didntWatch)
        #expect(episodes.fetchedIDs == [100])
        #expect(releases.asked == [7])
        #expect(lastNetwork == clock.now)

        let second = upcoming(.movies, "Second Movie", day: "2026-12-30")
        clock.advance(hours: 23)
        await coordinator.run()
        #expect(second.status == .didntWatch)
        #expect(episodes.fetchedIDs == [100])
        #expect(releases.asked == [7])

        clock.advance(hours: 2)
        await coordinator.run()
        #expect(releases.asked == [7, 7])
        #expect(lastNetwork == clock.now)
    }

    @Test func firstRunAfterUpgradeDownloadsEpisodesOfEveryLinkedShow() async throws {
        let imported = makeShow(context, title: "Sample Show", showStatus: nil)
        imported.tvNextEpisode = "S01E02"
        let ended = makeShow(context, title: "Old Show", status: .watched, showStatus: "Ended")
        ended.tvmazeID = 101
        _ = makeShow(context, title: "Unlinked Show", linked: false)
        episodes.set(showDetails(episodes: [remoteEp(1, 1, "2026-06-01"), remoteEp(1, 2, "2026-06-08")]))
        episodes.set(showDetails(id: 101, name: "Old Show", status: "Ended",
                                 episodes: [remoteEp(1, 1, "2025-06-01", id: 5)]))

        await coordinator().run()

        #expect(watchedCodes(imported) == ["S01E01"])
        #expect(imported.episodes.count == 2)
        #expect(watchedCodes(ended) == ["S01E01"])
        #expect(episodes.fetchedIDs.sorted() == [100, 101])
        #expect(lastNetwork == clock.now)
    }

    @Test func aShowNeverDownloadedDoesNotWaitForTheNextDay() async throws {
        ranBefore(hours: 1)
        let imported = makeShow(context)
        _ = syncedShow(101)
        episodes.set(showDetails(episodes: [remoteEp(1, 1, "2026-06-01")]))

        await coordinator().run()

        #expect(imported.episodes.count == 1)
        #expect(episodes.fetchedIDs == [100])
        #expect(releases.asked.isEmpty)
        #expect(lastNetwork == clock.now.addingTimeInterval(-3600))
    }

    @Test func endedShowsAreNeverCheckedAgain() async throws {
        _ = syncedShow(100, status: "Ended")
        // Downloaded, and TVmaze lists no episodes.
        let empty = makeShow(context, title: "Empty Show", showStatus: "Ended")
        empty.tvmazeID = 101
        empty.tvmazeUpdated = 10
        episodes.setUpdates([100: 99, 101: 99])

        await coordinator().run()
        ranBefore(hours: 48)
        await coordinator().run()

        #expect(episodes.fetchedIDs.isEmpty)
        #expect(lastNetwork == clock.now)
    }

    @Test func onlyChangedShowsAreRefetched() async throws {
        ranBefore(hours: 25)
        _ = syncedShow(100)
        _ = syncedShow(101)
        _ = syncedShow(102)
        episodes.setUpdates([100: 20, 101: 10])

        await coordinator().run()

        #expect(episodes.fetchedIDs == [100])
    }

    @Test func weekWindowAfterThreeDays() async throws {
        ranBefore(hours: 72)
        _ = syncedShow(100)
        _ = syncedShow(101)
        episodes.setUpdates([101: 20])

        await coordinator().run()
        #expect(episodes.requestedWindows == [.week])
        #expect(episodes.fetchedIDs == [101])

        // Too long ago for any window: every show, without asking what changed.
        clock.advance(hours: 8 * 24)
        await coordinator().run()
        #expect(episodes.requestedWindows == [.week])
        #expect(episodes.fetchedIDs.sorted() == [100, 101, 101])
    }

    @Test func releaseDatesUpdateOnlyLinkedUpcomingItemsAndNeverTitles() async throws {
        let movie = upcoming(.movies, "Example Movie", tmdb: 1)
        movie.directors = ["Example Director"]
        let game = upcoming(.videogames, "Example Game", igdb: 2)
        let unlinked = upcoming(.movies, "Unlinked Movie")
        let watched = upcoming(.movies, "Watched Movie", tmdb: 3)
        watched.status = .watched
        let unknown = upcoming(.movies, "Undated Movie", day: "2027-05-01", tmdb: 4)
        unknown.year = .year(2027)
        let day = try #require(ReleaseDay(iso: "2027-12-18"))
        for id in 1...3 { releases.set(ReleaseInfo(day: day), for: id) }
        releases.set(ReleaseInfo(day: nil), for: 4)

        await coordinator().run()

        #expect(releases.asked.sorted() == [1, 2, 4])
        for item in [movie, game] {
            #expect(item.releaseDay == day)
            #expect(item.year == .year(2027))
            #expect(item.releaseCheckedAt == clock.now)
            #expect(item.status == .upcoming)
        }
        #expect(movie.title == "Example Movie")
        #expect(movie.directors == ["Example Director"])
        #expect(unlinked.releaseDay == nil)
        #expect(watched.releaseDay == nil)
        #expect(watched.releaseCheckedAt == nil)
        // An online entry with no date erases nothing.
        #expect(unknown.releaseDay == ReleaseDay(iso: "2027-05-01"))
        #expect(unknown.year == .year(2027))
        #expect(!context.hasChanges)
    }

    @Test func aNewlyPastDateMovesTheItemInTheSameRun() async throws {
        let movie = upcoming(.movies, "Example Movie", tmdb: 1)
        releases.set(ReleaseInfo(day: ReleaseDay(iso: "2026-12-30")), for: 1)

        await coordinator().run()

        #expect(movie.status == .didntWatch)
        #expect(await notifier.posted.map(\.id) == ["release.\(movie.id.uuidString)"])
    }

    @Test func offlineKeepsLastNetworkUnchanged() async throws {
        ranBefore(hours: 48)
        let before = lastNetwork
        _ = upcoming(.movies, "Example Movie", tmdb: 1)
        _ = syncedShow(100)
        episodes.fail(with: .offline)

        await coordinator().run()

        #expect(lastNetwork == before)
        #expect(releases.asked.isEmpty)
        #expect(try issues().isEmpty)
    }

    @Test func aCancelledRequestIsNeitherAFailureNorAnIssue() async throws {
        _ = upcoming(.movies, "Example Movie", tmdb: 1)
        _ = makeShow(context)
        episodes.fail(with: .server(0))
        releases.fail(with: .server(0))

        await coordinator().run()

        #expect(lastNetwork == nil)
        #expect(try issues().isEmpty)
    }

    @Test func aShowTVmazeNoLongerHasDoesNotHoldTheOthersBack() async throws {
        _ = makeShow(context)

        await coordinator().run()

        #expect(lastNetwork == clock.now)
        #expect(try issues().isEmpty)
    }

    @Test func refusedKeyAddsOneIssue() async throws {
        _ = upcoming(.movies, "Example Movie", tmdb: 1)
        _ = upcoming(.movies, "Later Movie", tmdb: 2)
        _ = upcoming(.videogames, "Example Game", igdb: 3)
        releases.fail(with: .unauthorized)

        await coordinator().run()
        clock.advance(hours: 25)
        await coordinator().run()

        let found = try issues()
        #expect(found.map(\.title).sorted() == ["IGDB key refused", "TMDB key refused"])
        #expect(found.allSatisfy { $0.kind == "online" })
    }

    @Test func aSecondRunTheSameDayPostsNothingAgain() async throws {
        let movie = upcoming(.movies, "Example Movie", day: "2026-12-31")
        let coordinator = coordinator()

        await coordinator.run()
        await coordinator.run()

        #expect(movie.status == .didntWatch)
        #expect(await notifier.posted.map(\.id) == ["release.\(movie.id.uuidString)"])
    }

    @Test func comingBackToTheForegroundRunsAgainOnceLaunched() async throws {
        let first = upcoming(.movies, "Example Movie", day: "2026-12-31")
        let coordinator = coordinator()

        // Before the launch run, which waits for the notification permission.
        await coordinator.becameActive()
        #expect(first.status == .upcoming)
        await coordinator.launch()
        #expect(first.status == .didntWatch)

        let second = upcoming(.movies, "Second Movie", day: "2026-12-31")
        await coordinator.launch()
        #expect(second.status == .upcoming)
        await coordinator.becameActive()
        #expect(second.status == .didntWatch)
    }

    @Test func aClockSetBackwardsDoesNotHoldTheUpdateBack() async throws {
        ranBefore(hours: -48)
        _ = upcoming(.movies, "Later Movie", tmdb: 7)

        await coordinator().run()

        #expect(releases.asked == [7])
        #expect(lastNetwork == clock.now)
    }

    @Test func requestsToTVmazeArePaced() async throws {
        for id in 100...102 { newShow(id) }

        await coordinator().run()

        #expect(episodes.fetchedIDs == [100, 101, 102])
        #expect(pauses.taken == [.milliseconds(500), .milliseconds(500)])
    }

    @Test func aRateLimitedShowIsAskedAgainAfterAPause() async throws {
        let limited = newShow(100)
        newShow(101)
        episodes.fail(id: 100, with: .rateLimited)

        await coordinator().run()

        #expect(episodes.fetchedIDs == [100, 100, 101])
        #expect(pauses.taken == [.seconds(10), .milliseconds(500)])
        #expect(limited.episodes.count == 1)
        #expect(lastNetwork == clock.now)
    }

    @Test func aShowStillRateLimitedLeavesTheRunIncomplete() async throws {
        let limited = newShow(100)
        let other = newShow(101)
        episodes.fail(id: 100, with: .rateLimited, .rateLimited)

        await coordinator().run()

        #expect(episodes.fetchedIDs == [100, 100, 101])
        #expect(limited.episodes.isEmpty)
        #expect(other.episodes.count == 1)
        #expect(lastNetwork == nil)
    }

    @Test(.timeLimit(.minutes(1))) func cancelStopsTheRunAndWaitsForIt() async throws {
        for id in 100...102 { newShow(id) }
        pauses.hang(true)
        let coordinator = coordinator()
        let running = Task { await coordinator.run() }
        while pauses.taken.isEmpty { try await Task.sleep(for: .milliseconds(10)) }

        await coordinator.cancel()

        #expect(episodes.fetchedIDs == [100])
        #expect(lastNetwork == nil)
        await running.value

        // The next run starts afresh.
        pauses.hang(false)
        await coordinator.run()
        #expect(Set(episodes.fetchedIDs.dropFirst()) == [100, 101, 102])
        #expect(lastNetwork == clock.now)
    }

    @Test func aBlockedCoordinatorDoesNothing() async throws {
        let movie = upcoming(.movies, "Example Movie", day: "2026-12-31")
        newShow(100)
        let coordinator = coordinator()
        coordinator.isBlocked = { true }

        await coordinator.run()
        #expect(movie.status == .upcoming)
        #expect(episodes.fetchedIDs.isEmpty)

        coordinator.isBlocked = { false }
        await coordinator.run()
        #expect(movie.status == .didntWatch)
        #expect(episodes.fetchedIDs == [100])
    }

    @Test func onlineReleaseInfoAsksNothingWithoutAKeyOrForOtherEntries() async throws {
        let sources = OnlineSources(keys: APIKeyStore(store: InMemorySecretStore()), http: OfflineHTTPClient())
        let provider = OnlineReleaseInfo(sources: sources)
        let ids = OnlineIDs(tmdb: 1, igdb: 2)
        for section in [CatalogSection.movies, .tvShows, .videogames, .books] {
            #expect(try await provider.releaseInfo(section: section, ids: ids) == nil)
        }
    }
}
