import Foundation
import SwiftData
import Testing
@testable import ContentManager

@MainActor
struct ShowHeaderTests {
    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }

    init() throws {
        container = try CatalogStore.makeContainer(inMemory: true)
    }

    @Test func infoLineJoinsKnownParts() {
        let show = makeShow(context)
        show.year = .year(2025)
        show.tvRuntime = 50
        show.tvNetwork = "Example Network"
        #expect(ShowHeader.infoLine(for: show) == "2025 · 50 min · Running · Example Network")
    }

    @Test func infoLineSkipsMissingParts() {
        let show = makeShow(context, showStatus: nil)
        #expect(ShowHeader.infoLine(for: show) == "")
        show.year = .tba
        show.tvNetwork = ""
        show.tvShowStatus = "Ended"
        #expect(ShowHeader.infoLine(for: show) == "Ended")
        show.year = .year(2025)
        show.tvShowStatus = ""
        show.tvRuntime = 45
        #expect(ShowHeader.infoLine(for: show) == "2025 · 45 min")
    }

    @Test func nextPillCountsDownToTheNextEpisode() {
        let show = makeShow(context, episodes: [
            Ep(number: 1, air: "2026-06-01"),
            Ep(season: 2, number: 1, air: "2027-03-17"),
            Ep(season: 2, number: 2, air: nil),
        ])
        #expect(ShowHeader.nextPill(for: show, today: tvToday) == "Next: S02E01 · in 76 days")
    }

    @Test func nextPillSaysTBAWithoutADate() {
        let show = makeShow(context, episodes: [
            Ep(number: 1, air: "2026-06-01"),
            Ep(season: 2, number: 1, air: nil),
        ])
        #expect(ShowHeader.nextPill(for: show, today: tvToday) == "Next: S02E01 · TBA")
    }

    @Test func nextPillIsNilWhenEveryEpisodeHasAired() {
        let show = makeShow(context, episodes: makeSeason(1, count: 3, aired: 3))
        #expect(ShowHeader.nextPill(for: show, today: tvToday) == nil)
        #expect(ShowHeader.nextPill(for: makeShow(context, title: "Example Show"), today: tvToday) == nil)
    }
}
