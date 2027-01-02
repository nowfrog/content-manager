import Foundation
import SwiftData
import Testing
@testable import ContentManager

@MainActor
struct ReleaseCheckerTests {
    private let container: ModelContainer
    private let defaults: UserDefaults
    private let notifier = RecordingNotifier()

    private var context: ModelContext { container.mainContext }

    init() throws {
        container = try CatalogStore.makeContainer(inMemory: true)
        defaults = try #require(UserDefaults(suiteName: "ReleaseCheckerTests.\(UUID().uuidString)"))
    }

    private func checker(notifier: (any LocalNotifier)? = nil) -> ReleaseChecker {
        ReleaseChecker(context: context, notifier: notifier ?? self.notifier, defaults: defaults)
    }

    private func upcoming(_ section: CatalogSection, _ title: String, day: String?,
                          year: ItemYear = .year(2026)) -> CatalogItem {
        let item = CatalogItem(section: section, title: title)
        item.status = .upcoming
        item.year = year
        item.releaseDay = day.flatMap(ReleaseDay.init(iso:))
        context.insert(item)
        return item
    }

    private func release(_ item: CatalogItem, _ status: String) -> LocalNotification {
        LocalNotification(id: "release.\(item.id.uuidString)", title: "\(item.title) is out",
                          body: "Moved to \(status).")
    }

    @Test func upcomingMovieReleasedTodayMovesToDidntWatchAndNotifies() async throws {
        let movie = upcoming(.movies, "Example Movie", day: "2026-12-31")
        let later = upcoming(.movies, "Later Movie", day: "2027-01-01")

        #expect(try await checker().run(today: tvToday) == 1)

        #expect(movie.status == .didntWatch)
        #expect(later.status == .upcoming)
        #expect(await notifier.posted == [release(movie, "Didn't Watch")])
        #expect(!context.hasChanges)
        #expect(defaults.string(forKey: "release.lastCheckDay") == "2026-12-31")
    }

    @Test func upcomingGameMovesToBacklog() async throws {
        let game = upcoming(.videogames, "Example Game", day: "2026-11-02")
        #expect(try await checker().run(today: tvToday) == 1)
        #expect(game.status == .backlog)
        #expect(await notifier.posted == [release(game, "Backlog")])
    }

    @Test func upcomingBookMovesToUnread() async throws {
        let book = upcoming(.books, "Sample Book", day: "2026-12-30")
        #expect(try await checker().run(today: tvToday) == 1)
        #expect(book.status == .unread)
        #expect(await notifier.posted == [release(book, "Unread")])
    }

    @Test func yearOnlyUpcomingNeverMoves() async throws {
        let past = upcoming(.videogames, "Example Game", day: nil, year: .year(2020))
        let tba = upcoming(.books, "Sample Book", day: nil, year: .tba)
        #expect(try await checker().run(today: tvToday) == 0)
        #expect(past.status == .upcoming)
        #expect(tba.status == .upcoming)
        #expect(await notifier.posted.isEmpty)
    }

    @Test func runningTwiceTheSameDayNotifiesOnce() async throws {
        let movie = upcoming(.movies, "Example Movie", day: "2026-12-31")
        #expect(try await checker().run(today: tvToday) == 1)
        #expect(try await checker().run(today: tvToday) == 0)
        #expect(movie.status == .didntWatch)
        #expect(await notifier.posted == [release(movie, "Didn't Watch")])
    }

    @Test func notificationsOffStillMovesStatus() async throws {
        let movie = upcoming(.movies, "Example Movie", day: "2026-12-31")
        let gated = GatedNotifier(base: notifier, isEnabled: { false })
        #expect(try await checker(notifier: gated).run(today: tvToday) == 1)
        #expect(movie.status == .didntWatch)
        #expect(await notifier.posted.isEmpty)
    }

    @Test func upcomingShowWithAiredPilotBecomesDidntWatch() async throws {
        let aired = makeShow(context, title: "Sample Show", status: .upcoming, episodes: [
            Ep(number: 1, air: "2026-12-31"), Ep(number: 2, air: "2027-01-07"),
        ])
        let waiting = makeShow(context, title: "Later Show", status: .upcoming, episodes: [
            Ep(number: 1, air: "2027-01-07"),
        ])

        #expect(try await checker().run(today: tvToday) == 1)

        #expect(aired.status == .didntWatch)
        #expect(waiting.status == .upcoming)
        #expect(await notifier.posted == [release(aired, "Didn't Watch")])
    }

    @Test func newEpisodeOfUpToDateShowNotifiesOnce() async throws {
        defaults.set("2026-12-20", forKey: "release.lastCheckDay")
        let show = makeShow(context, episodes: [
            Ep(number: 1, air: "2026-12-20", watched: true),
            Ep(number: 2, air: "2026-12-24"),
            Ep(number: 3, air: "2026-12-31"),
            Ep(number: 4, air: "2027-01-07"),
        ])
        // Behind before the last check: not told about new episodes.
        _ = makeShow(context, title: "Behind Show", episodes: [
            Ep(number: 1, air: "2026-12-01"), Ep(number: 2, air: "2026-12-31"),
        ])

        #expect(try await checker().run(today: tvToday) == 0)
        _ = try await checker().run(today: tvToday)

        #expect(show.status == .watching)
        #expect(await notifier.posted == [
            LocalNotification(id: "episode.\(show.id.uuidString).S01E03", title: "Sample Show",
                              body: "S01E03 is out."),
        ])
    }

    @Test func aNewEpisodeAlreadyWatchedIsNotAnnounced() async throws {
        defaults.set("2026-12-20", forKey: "release.lastCheckDay")
        _ = makeShow(context, episodes: [
            Ep(number: 1, air: "2026-12-20", watched: true),
            Ep(number: 2, air: "2026-12-24", watched: true),
        ])

        _ = try await checker().run(today: tvToday)

        #expect(await notifier.posted.isEmpty)
    }

    @Test func firstRunSendsNoEpisodeNotifications() async throws {
        _ = makeShow(context, episodes: [
            Ep(number: 1, air: "2026-06-01", watched: true), Ep(number: 2, air: "2026-12-31"),
        ])
        #expect(try await checker().run(today: tvToday) == 0)
        #expect(await notifier.posted.isEmpty)
        #expect(defaults.string(forKey: "release.lastCheckDay") == "2026-12-31")
    }

    @Test func aFailedSavePostsNothingAndRecordsAnIssueUntilItWorks() async throws {
        let movie = upcoming(.movies, "Example Movie", day: "2026-12-31")
        try context.save()
        struct SaveFailed: Error {}
        final class SaveCounter { var count = 0 }
        let saves = SaveCounter()
        let failing = ReleaseChecker(context: context, notifier: notifier, defaults: defaults, save: { context in
            saves.count += 1
            if saves.count == 1 { throw SaveFailed() }
            try context.save()
        })

        await #expect(throws: SaveFailed.self) { try await failing.run(today: tvToday) }

        #expect(movie.status == .upcoming)
        #expect(await notifier.posted.isEmpty)
        #expect(defaults.string(forKey: "release.lastCheckDay") == nil)
        let issues = try context.fetch(FetchDescriptor<CatalogIssue>())
        #expect(issues.map(\.title) == ["Example Movie"])
        #expect(issues.map(\.itemID) == [movie.id])

        #expect(try await failing.run(today: tvToday) == 1)
        #expect(movie.status == .didntWatch)
        #expect(await notifier.posted == [release(movie, "Didn't Watch")])
        #expect(try context.fetchCount(FetchDescriptor<CatalogIssue>()) == 0)
    }
}
