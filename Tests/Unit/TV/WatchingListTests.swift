import Foundation
import SwiftData
import Testing
@testable import ContentManager

@MainActor @Suite struct WatchingListTests {
    let container: ModelContainer
    let context: ModelContext

    init() throws {
        container = try CatalogStore.makeContainer(inMemory: true)
        context = ModelContext(container)
    }

    private func titles(_ rows: [WatchingRow]) -> [String] {
        rows.map(\.show.title)
    }

    @Test func oneGroupPerShow() {
        let shows = [
            makeShow(context, title: "Behind", episodes: makeSeason(1, count: 3, aired: 3, watched: 1)),
            makeShow(context, title: "Caught Up", episodes: makeSeason(1, count: 3, aired: 2, watched: 2)),
            makeShow(context, title: "No Episodes"),
            makeShow(context, title: "Unlinked", linked: false),
        ]
        let lists = WatchingList.make(shows, today: tvToday)

        #expect(titles(lists.upToDate) == ["Caught Up", "No Episodes"])
        #expect(titles(lists.toWatch) == ["Behind", "Unlinked"])
        let ids = (lists.upToDate + lists.toWatch).map(\.id)
        #expect(ids.count == shows.count)
        #expect(Set(ids) == Set(shows.map(\.id)))
    }

    @Test func toWatchWinsOverAKnownNextDate() {
        let show = makeShow(context, episodes: [
            Ep(number: 1, air: "2026-12-01", watched: true),
            Ep(number: 2, air: "2026-12-08"),
            Ep(number: 3, air: "2027-01-05"),
        ])
        let lists = WatchingList.make([show], today: tvToday)

        #expect(lists.upToDate.isEmpty)
        #expect(lists.toWatch.count == 1)
        let row = lists.toWatch.first
        #expect(row?.subtitle == "S01E02")
        #expect(row?.episodeTitle == "Episode 2")
        #expect(row?.next?.code.text == "S01E02")
    }

    @Test func upToDateSortedByNextDateThenTBA() {
        func show(_ title: String, next air: String?) -> CatalogItem {
            makeShow(context, title: title, episodes: [
                Ep(number: 1, air: "2026-06-01", watched: true),
                Ep(season: 2, number: 1, air: air),
            ])
        }
        let shows = [
            show("Undated B", next: nil),
            show("Later", next: "2027-03-17"),
            show("Soon B", next: "2027-01-05"),
            makeShow(context, title: "Undated A", episodes: [Ep(number: 1, air: "2026-06-01", watched: true)]),
            show("Soon A", next: "2027-01-05"),
        ]
        let rows = WatchingList.make(shows, today: tvToday).upToDate

        #expect(titles(rows) == ["Soon A", "Soon B", "Later", "Undated A", "Undated B"])
        #expect(rows.map(\.subtitle) == ["S02E01 · in 5 days", "S02E01 · in 5 days", "S02E01 · in 76 days",
                                          "TBA", "S02E01 · TBA"])
        #expect(rows.allSatisfy { $0.next == nil && $0.episodeTitle == nil })
    }

    @Test func unlinkedLastInToWatchWithNotLinked() {
        let shows = [
            makeShow(context, title: "Alpha Unlinked", linked: false),
            makeShow(context, title: "Zulu", episodes: makeSeason(1, count: 2, aired: 2)),
            makeShow(context, title: "bravo", episodes: makeSeason(1, count: 2, aired: 2)),
        ]
        let rows = WatchingList.make(shows, today: tvToday).toWatch

        #expect(titles(rows) == ["bravo", "Zulu", "Alpha Unlinked"])
        #expect(rows.map(\.subtitle) == ["S01E01 · +1 left", "S01E01 · +1 left", "Not linked"])
        #expect(rows.last?.next == nil)
        #expect(rows.last?.episodeTitle == nil)
    }

    @Test func onlyWatchingShows() {
        let episodes = makeSeason(1, count: 2, aired: 2)
        var shows = [makeShow(context, title: "Watching", episodes: episodes)]
        for status in [ItemStatus.upcoming, .didntWatch, .watched] {
            shows.append(makeShow(context, title: status.title, status: status, episodes: episodes))
        }
        let movie = CatalogItem(section: .movies, title: "Example Movie")
        movie.status = .watching
        context.insert(movie)
        shows.append(movie)
        let lists = WatchingList.make(shows, today: tvToday)

        #expect(lists.upToDate.isEmpty)
        #expect(titles(lists.toWatch) == ["Watching"])
    }
}
