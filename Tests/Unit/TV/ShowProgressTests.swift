import Foundation
import SwiftData
import Testing
@testable import ContentManager

@MainActor @Suite struct ShowProgressTests {
    let container: ModelContainer
    let context: ModelContext

    init() throws {
        container = try CatalogStore.makeContainer(inMemory: true)
        context = ModelContext(container)
    }

    @Test func seasonTitleCountsWatchedOverAired() {
        let show = makeShow(context, episodes: makeSeason(1, count: 12, aired: 10, watched: 6)
            + makeSeason(2, count: 3, aired: 0))
        let progress = ShowProgress(show: show, today: tvToday)

        #expect(progress.seasons.map(\.number) == [1, 2])
        let first = progress.seasons[0]
        #expect(first.title == "Season 1 (6/10)")
        #expect(first.watched == 6)
        #expect(first.aired == 10)
        #expect(first.episodes.map(\.number) == Array(1...12))
        #expect(progress.seasons[1].title == "Season 2 (0/0)")
    }

    @Test func seasonEpisodesAreInNumberOrder() {
        let show = makeShow(context, episodes: [Ep(number: 3), Ep(number: 1), Ep(number: 2)])
        let progress = ShowProgress(show: show, today: tvToday)
        #expect(progress.seasons[0].episodes.map(\.number) == [1, 2, 3])
    }

    @Test func toWatchTextShowsNextAndTheRestLeft() {
        // S01E18 … S01E47 aired and unwatched: the next one plus 29 more.
        let show = makeShow(context, episodes: makeSeason(1, count: 47, aired: 47, watched: 17))
        let progress = ShowProgress(show: show, today: tvToday)
        #expect(progress.nextToWatch?.code.text == "S01E18")
        #expect(progress.leftAfterNext == 29)
        #expect(progress.toWatchText == "S01E18 · +29 left")

        let last = makeShow(context, episodes: makeSeason(1, count: 18, aired: 18, watched: 17))
        let lastProgress = ShowProgress(show: last, today: tvToday)
        #expect(lastProgress.leftAfterNext == 0)
        #expect(lastProgress.toWatchText == "S01E18")
    }

    @Test func toWatchEvenWhenTheNextNewDateIsKnown() {
        let show = makeShow(context, episodes: [
            Ep(number: 1, air: "2026-12-01", watched: true),
            Ep(number: 2, air: "2026-12-08"),
            Ep(number: 3, air: "2027-01-05"),
        ])
        let progress = ShowProgress(show: show, today: tvToday)
        #expect(progress.group == .toWatch)
        #expect(!progress.allAiredWatched)
        #expect(progress.nextToWatch?.code.text == "S01E02")
        #expect(progress.nextUpcoming?.code.text == "S01E03")
    }

    @Test func upToDateWhenEveryAiredIsWatched() {
        let show = makeShow(context, episodes: [
            Ep(number: 1, air: "2026-12-01", watched: true),
            Ep(number: 2, air: "2026-12-08", watched: true),
            Ep(number: 3, air: "2027-01-05"),
        ])
        let progress = ShowProgress(show: show, today: tvToday)
        #expect(progress.group == .upToDate)
        #expect(progress.allAiredWatched)
        #expect(progress.nextToWatch == nil)
        #expect(progress.toWatchText == nil)
        #expect(progress.nextUpcoming?.code.text == "S01E03")
    }

    @Test func unlinkedShowIsNotLinked() {
        let show = makeShow(context, linked: false, episodes: [Ep(number: 1, air: "2026-12-01")])
        #expect(ShowProgress(show: show, today: tvToday).group == .notLinked)
        let empty = makeShow(context, linked: false)
        #expect(ShowProgress(show: empty, today: tvToday).group == .notLinked)
    }

    @Test func upcomingText() {
        let dated = makeShow(context, episodes: makeSeason(1, count: 2, aired: 2, watched: 2)
            + [Ep(season: 2, number: 1, air: "2027-03-17"), Ep(season: 2, number: 2, air: "2027-03-24")])
        #expect(ShowProgress(show: dated, today: tvToday).upcomingText(today: tvToday) == "S02E01 · in 76 days")

        let undated = makeShow(context, episodes: makeSeason(1, count: 2, aired: 2, watched: 2)
            + [Ep(season: 2, number: 1)])
        #expect(ShowProgress(show: undated, today: tvToday).upcomingText(today: tvToday) == "S02E01 · TBA")

        let none = makeShow(context, episodes: makeSeason(1, count: 2, aired: 2, watched: 2))
        let progress = ShowProgress(show: none, today: tvToday)
        #expect(progress.nextUpcoming == nil)
        #expect(progress.upcomingText(today: tvToday) == "TBA")
    }

    @Test func nextUpcomingOfAShowNotStartedIsItsFirstEpisode() {
        let show = makeShow(context, episodes: [Ep(number: 2, air: "2027-02-01"), Ep(number: 1, air: "2027-01-25")])
        let progress = ShowProgress(show: show, today: tvToday)
        #expect(progress.nextUpcoming?.code.text == "S01E01")
        #expect(progress.group == .upToDate)
        #expect(progress.upcomingText(today: tvToday) == "S01E01 · in 25 days")
    }

    @Test func episodeAiringTodayCountsAsAired() {
        let show = makeShow(context, episodes: [
            Ep(number: 1, air: "2026-12-24", watched: true),
            Ep(number: 2, air: "2026-12-31"),
            Ep(number: 3, air: "2027-01-07"),
        ])
        let progress = ShowProgress(show: show, today: tvToday)
        #expect(progress.group == .toWatch)
        #expect(progress.nextToWatch?.code.text == "S01E02")
        #expect(progress.seasons[0].title == "Season 1 (1/2)")
        #expect(progress.nextUpcoming?.code.text == "S01E03")

        let dayBefore = ReleaseDay(iso: "2026-12-30")!
        #expect(ShowProgress(show: show, today: dayBefore).group == .upToDate)
    }
}
