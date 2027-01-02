import Foundation
import SwiftData
import Testing
@testable import ContentManager

@MainActor @Suite struct ShowTicksTests {
    let container: ModelContainer
    let context: ModelContext

    init() throws {
        container = try CatalogStore.makeContainer(inMemory: true)
        context = ModelContext(container)
    }

    @Test func tickingFirstEpisodeOfDidntWatchMakesItWatching() throws {
        let show = makeShow(context, status: .didntWatch, episodes: makeSeason(1, count: 3, aired: 3))
        ShowTicks.setWatched(try #require(findEpisode(show, "S01E01")), true, today: tvToday)
        #expect(show.status == .watching)
        #expect(watchedCodes(show) == ["S01E01"])
    }

    @Test func untickingNeverChangesTheStatus() throws {
        let show = makeShow(context, status: .watched, episodes: makeSeason(1, count: 2, aired: 2, watched: 2))
        ShowTicks.setWatched(try #require(findEpisode(show, "S01E02")), false, today: tvToday)
        #expect(show.status == .watched)
        #expect(watchedCodes(show) == ["S01E01"])
    }

    @Test func tickingLastAiredOfAnEndedShowMakesItWatched() throws {
        let show = makeShow(context, status: .watching, showStatus: "Ended",
                            episodes: makeSeason(1, count: 3, aired: 3, watched: 1))
        ShowTicks.setWatched(try #require(findEpisode(show, "S01E02")), true, today: tvToday)
        #expect(show.status == .watching)
        ShowTicks.setWatched(try #require(findEpisode(show, "S01E03")), true, today: tvToday)
        #expect(show.status == .watched)

        // A running show stays Watching.
        let running = makeShow(context, status: .watching, showStatus: "Running",
                               episodes: makeSeason(1, count: 2, aired: 2, watched: 1))
        ShowTicks.setWatched(try #require(findEpisode(running, "S01E02")), true, today: tvToday)
        #expect(running.status == .watching)

        // Didn't Watch, Ended, one episode: Watching and then Watched in one tick.
        let single = makeShow(context, status: .didntWatch, showStatus: "Ended",
                              episodes: makeSeason(1, count: 1, aired: 1))
        ShowTicks.setWatched(try #require(findEpisode(single, "S01E01")), true, today: tvToday)
        #expect(single.status == .watched)
    }

    @Test func tickingASeasonMarksOnlyAiredEpisodes() {
        let show = makeShow(context, status: .didntWatch,
                            episodes: makeSeason(1, count: 4, aired: 2) + makeSeason(2, count: 2, aired: 2))
        ShowTicks.setSeason(1, of: show, watched: true, today: tvToday)
        #expect(watchedCodes(show) == ["S01E01", "S01E02"])
        #expect(show.status == .watching)

        ShowTicks.setSeason(1, of: show, watched: false, today: tvToday)
        #expect(watchedCodes(show).isEmpty)
        #expect(show.status == .watching)
    }

    @Test func tickingTheLastSeasonOfAnEndedShowMakesItWatched() {
        let show = makeShow(context, status: .watching, showStatus: "Ended",
                            episodes: makeSeason(1, count: 2, aired: 2, watched: 2) + makeSeason(2, count: 2, aired: 2))
        ShowTicks.setSeason(2, of: show, watched: true, today: tvToday)
        #expect(show.status == .watched)
    }

    @Test func settingWatchedTicksEveryAired() {
        let show = makeShow(context, status: .didntWatch,
                            episodes: makeSeason(1, count: 3, aired: 3) + makeSeason(2, count: 2, aired: 1))
        let followUp = ShowTicks.setStatus(.watched, of: show, today: tvToday)
        #expect(followUp == .none)
        #expect(show.status == .watched)
        #expect(watchedCodes(show) == ["S01E01", "S01E02", "S01E03", "S02E01"])
    }

    @Test func settingDidntWatchAsksBeforeClearing() {
        let show = makeShow(context, status: .watching, episodes: makeSeason(1, count: 3, aired: 3, watched: 2))
        let followUp = ShowTicks.setStatus(.didntWatch, of: show, today: tvToday)
        #expect(followUp == .askToClearTicks)
        #expect(show.status == .didntWatch)
        // Nothing is cleared until the user answers.
        #expect(watchedCodes(show) == ["S01E01", "S01E02"])

        ShowTicks.clearTicks(of: show)
        #expect(watchedCodes(show).isEmpty)
        #expect(show.status == .didntWatch)

        // With no ticks there is nothing to ask.
        #expect(ShowTicks.setStatus(.didntWatch, of: show, today: tvToday) == .none)
    }

    @Test func settingWatchingLeavesTicks() {
        let show = makeShow(context, status: .didntWatch, episodes: makeSeason(1, count: 3, aired: 3, watched: 1))
        #expect(ShowTicks.setStatus(.watching, of: show, today: tvToday) == .none)
        #expect(show.status == .watching)
        #expect(watchedCodes(show) == ["S01E01"])

        #expect(ShowTicks.setStatus(.upcoming, of: show, today: tvToday) == .none)
        #expect(show.status == .upcoming)
        #expect(watchedCodes(show) == ["S01E01"])
    }
}
