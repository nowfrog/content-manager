import Foundation
import SwiftData
import Testing
import UIKit
@testable import ContentManager

/// A store in its own temporary directory.
private func makeStore() -> (CoverStore, URL) {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    return (CoverStore(directory: dir), dir)
}

@MainActor private func makePNG() -> Data {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let size = CGSize(width: 40, height: 60)
    return UIGraphicsImageRenderer(size: size, format: format).pngData { context in
        UIColor.red.setFill()
        context.fill(CGRect(origin: .zero, size: size))
    }
}

/// True when both the cover and its thumbnail are on disk.
private func hasFiles(_ name: String, in store: CoverStore) -> Bool {
    [false, true].allSatisfy { thumbnail in
        store.url(for: name, thumbnail: thumbnail).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
    }
}

private func hasNoFiles(_ name: String, in store: CoverStore) -> Bool {
    [false, true].allSatisfy { thumbnail in
        store.url(for: name, thumbnail: thumbnail).map { !FileManager.default.fileExists(atPath: $0.path) } ?? false
    }
}

/// `apply` only writes to an item that is still in a context.
@MainActor private func inserted(_ item: CatalogItem, in container: ModelContainer) throws -> CatalogItem {
    container.mainContext.insert(item)
    try container.mainContext.save()
    return item
}

private func fileCount(in directory: URL) -> Int {
    (try? FileManager.default.contentsOfDirectory(atPath: directory.path).count) ?? 0
}

@MainActor
struct ItemDraftTests {
    @Test func draftValidation() {
        var draft = ItemDraft(section: .books)
        #expect(draft.validationMessage == "Title is required")
        draft.title = "   "
        #expect(draft.validationMessage == "Title is required")
        draft.title = "Dune"
        draft.yearText = "abc"
        #expect(draft.validationMessage == "Enter a 4-digit year or TBA")
        for valid in ["", "1965", "tba", " TBA "] {
            draft.yearText = valid
            #expect(draft.validationMessage == nil, "year '\(valid)'")
        }
    }

    @Test func draftNormalizesWhitespace() async throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        var draft = ItemDraft(section: .mangas)
        draft.title = "  Akira  "
        draft.authors = ["  ", " Otomo "]
        let item = try await draft.makeItem(section: .mangas, coverStore: store)
        #expect(item.title == "Akira")
        #expect(item.authors == ["Otomo"])

        draft.title = " The   Long \t Way \n Home "
        draft.series = "  Dragon   Ball "
        draft.notes = "  first line\n\nsecond   line \n"
        let other = try await draft.makeItem(section: .mangas, coverStore: store)
        #expect(other.title == "The Long Way Home")
        #expect(other.series == "Dragon Ball")
        #expect(other.notes == "first line\n\nsecond   line")
    }

    @Test func draftRoundTripsItem() async throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let item = CatalogItem(section: .videogames, title: "Chrono Trigger")
        item.year = .year(1995)
        item.status = .playing
        item.notes = "New Game+"
        item.platform = "Super Nintendo"
        item.region = .japan
        item.authors = ["A"]
        item.series = "S"
        item.volume = "2"
        item.language = "Japanese"
        item.directors = ["D"]
        item.actors = ["X", "Y"]
        item.coverFileName = "existing.jpg"
        let container = try CatalogStore.makeContainer(inMemory: true)
        _ = try inserted(item, in: container)

        let draft = ItemDraft(item: item)
        try await draft.apply(to: item, coverStore: store)

        #expect(item.title == "Chrono Trigger")
        #expect(item.year == .year(1995))
        #expect(item.status == .playing)
        #expect(item.notes == "New Game+")
        #expect(item.platform == "Super Nintendo")
        #expect(item.region == .japan)
        #expect(item.authors == ["A"])
        #expect(item.series == "S")
        #expect(item.volume == "2")
        #expect(item.language == "Japanese")
        #expect(item.directors == ["D"])
        #expect(item.actors == ["X", "Y"])
        #expect(item.coverFileName == "existing.jpg")
        #expect(ItemDraft(item: item) == draft)
    }

    @Test func newGameDraftDefaultsToUpcomingForTBA() {
        var draft = ItemDraft(section: .videogames)
        #expect(draft.status == .backlog)
        draft.yearText = "TBA"
        #expect(draft.status == .upcoming)
        draft.yearText = "1999"
        #expect(draft.status == .backlog)
        // Once chosen by hand, the status no longer follows the year.
        draft.status = .played
        draft.yearText = "TBA"
        #expect(draft.status == .played)
    }

    @Test func aPreselectedStatusDoesNotFollowTheYear() {
        var draft = ItemDraft(section: .videogames, status: .playing)
        #expect(draft.status == .playing)
        draft.yearText = "TBA"
        #expect(draft.status == .playing)
        // Without one, the year decides.
        #expect(ItemDraft(section: .videogames, status: nil).status == .backlog)
    }

    @Test func prefillFillsOnlyTitleYearAndIDs() async throws {
        let ids = OnlineIDs(tmdb: 9, imdb: "tt0000009", tvmaze: 19, igdb: 29, isbn: "9780000000009")
        let result = SearchResult(
            id: "igdb:29", title: "  Example   Game ", year: .year(2011), releaseDay: ReleaseDay(iso: "2011-05-06"),
            coverURL: URL(string: "https://example.com/cover.jpg"), platforms: ["PlayStation 5", "Nintendo 3DS"],
            ids: ids, regionalTitles: [.ntsc: "Example Game: Americas"])
        let today = try #require(ReleaseDay(iso: "2027-01-02"))

        let draft = ItemDraft(section: .videogames, status: .playing, prefill: result, today: today)
        #expect(draft.title == "Example Game")
        #expect(draft.yearText == "2011")
        #expect(draft.status == .playing)
        #expect(draft.onlineIDs == ids)
        #expect(draft.releaseDay == nil)
        #expect(draft.authors.isEmpty && draft.directors.isEmpty && draft.actors.isEmpty)
        #expect(draft.series.isEmpty && draft.volume.isEmpty && draft.language.isEmpty && draft.notes.isEmpty)
        #expect(draft.platform.isEmpty)
        #expect(draft.region == nil)
        #expect(draft.pendingCoverData == nil)

        // Without a status, a released entry gets the section's released one.
        #expect(ItemDraft(section: .videogames, prefill: result, today: today).status == .backlog)
        #expect(ItemDraft(section: .movies, prefill: result, today: today).status == .didntWatch)

        // The ids are stored with the new item.
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let item = try await draft.makeItem(section: .videogames, coverStore: store)
        #expect(item.tmdbID == 9)
        #expect(item.imdbID == "tt0000009")
        #expect(item.tvmazeID == 19)
        #expect(item.igdbID == 29)
        #expect(item.isbn == "9780000000009")
        #expect(ItemDraft(item: item).onlineIDs == ids)
    }

    @Test func futureReleaseDayMakesItUpcomingWithTheDate() throws {
        let day = try #require(ReleaseDay(iso: "2027-03-04"))
        let today = try #require(ReleaseDay(iso: "2027-01-02"))
        let result = SearchResult(
            id: "tmdb:9", title: "Sample Movie", year: .year(2027), releaseDay: day, coverURL: nil,
            platforms: [], ids: OnlineIDs(tmdb: 9), regionalTitles: [:])

        // Even a status passed by the list gives way to Upcoming.
        let draft = ItemDraft(section: .movies, status: .watched, prefill: result, today: today)
        #expect(draft.status == .upcoming)
        #expect(draft.releaseDay == day)
        #expect(draft.yearText == "2027")

        // A TBA year, or a year after this one, is Upcoming too, without a day.
        for year in [ItemYear.tba, .year(2028)] {
            let later = SearchResult(
                id: "tmdb:10", title: "Sample Movie", year: year, releaseDay: nil, coverURL: nil,
                platforms: [], ids: OnlineIDs(tmdb: 10), regionalTitles: [:])
            let upcoming = ItemDraft(section: .movies, status: .watched, prefill: later, today: today)
            #expect(upcoming.status == .upcoming, "\(year)")
            #expect(upcoming.releaseDay == nil)
        }
    }

    @Test func pastReleaseDayKeepsOnlyTheYear() throws {
        let today = try #require(ReleaseDay(iso: "2027-01-02"))
        for iso in ["2027-01-02", "2026-12-31"] {
            let day = try #require(ReleaseDay(iso: iso))
            let result = SearchResult(
                id: "tmdb:9", title: "Sample Movie", year: .year(day.year), releaseDay: day, coverURL: nil,
                platforms: [], ids: OnlineIDs(tmdb: 9), regionalTitles: [:])
            let draft = ItemDraft(section: .movies, prefill: result, today: today)
            #expect(draft.releaseDay == nil, "\(iso)")
            #expect(draft.yearText == String(day.year))
            #expect(draft.status == .didntWatch)
            #expect(ItemDraft(section: .movies, status: .watching, prefill: result, today: today).status == .watching)
        }
    }

    @Test func applyReplacingCoverDeletesOldFile() async throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        var draft = ItemDraft(section: .books)
        draft.title = "Dune"
        draft.pendingCoverData = makePNG()
        let item = try await draft.makeItem(section: .books, coverStore: store)
        let container = try CatalogStore.makeContainer(inMemory: true)
        _ = try inserted(item, in: container)
        let old = try #require(item.coverFileName)
        #expect(hasFiles(old, in: store))

        var edit = ItemDraft(item: item)
        edit.pendingCoverData = makePNG()
        try await edit.apply(to: item, coverStore: store)

        let new = try #require(item.coverFileName)
        #expect(new != old)
        #expect(hasFiles(new, in: store))
        #expect(hasNoFiles(old, in: store))
    }

    @Test func removeCoverDeletesFiles() async throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        var draft = ItemDraft(section: .books)
        draft.title = "Dune"
        draft.pendingCoverData = makePNG()
        let item = try await draft.makeItem(section: .books, coverStore: store)
        let container = try CatalogStore.makeContainer(inMemory: true)
        _ = try inserted(item, in: container)
        let old = try #require(item.coverFileName)

        var edit = ItemDraft(item: item)
        edit.removeCover = true
        try await edit.apply(to: item, coverStore: store)

        #expect(item.coverFileName == nil)
        #expect(hasNoFiles(old, in: store))
    }

    /// An item the editor would not accept can still change its cover, and nothing else.
    @Test func coverChangesSkipValidationAndLeaveOtherValues() async throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let container = try CatalogStore.makeContainer(inMemory: true)
        let item = CatalogItem(section: .books, title: "")
        item.year = .year(0)
        item.notes = "  as   stored  "
        item.authors = [" A ", ""]
        item.status = .beingRead
        _ = try inserted(item, in: container)

        func expectOtherValuesUntouched() {
            #expect(item.title == "")
            #expect(item.year == .year(0))
            #expect(item.notes == "  as   stored  ")
            #expect(item.authors == [" A ", ""])
            #expect(item.status == .beingRead)
        }

        try await ItemDraft.changeCover(of: item, to: makePNG(), coverStore: store)
        let first = try #require(item.coverFileName)
        #expect(hasFiles(first, in: store))
        expectOtherValuesUntouched()

        try await ItemDraft.changeCover(of: item, to: makePNG(), coverStore: store)
        let second = try #require(item.coverFileName)
        #expect(hasFiles(second, in: store))
        #expect(hasNoFiles(first, in: store))

        await #expect(throws: CoverError.notAnImage) {
            try await ItemDraft.changeCover(of: item, to: Data("hello".utf8), coverStore: store)
        }
        #expect(item.coverFileName == second)

        try await ItemDraft.changeCover(of: item, to: nil, coverStore: store)
        #expect(item.coverFileName == nil)
        #expect(hasNoFiles(second, in: store))
        #expect(!container.mainContext.hasChanges)
        expectOtherValuesUntouched()
    }

    @Test func coverChangeOfADeletedItemThrowsAndLeavesNoFiles() async throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let container = try CatalogStore.makeContainer(inMemory: true)
        let item = try inserted(CatalogItem(section: .books, title: "Dune"), in: container)
        container.mainContext.delete(item)

        await #expect(throws: ItemGone.self) {
            try await ItemDraft.changeCover(of: item, to: makePNG(), coverStore: store)
        }
        #expect(fileCount(in: dir) == 0)
    }

    @Test func savingANewTBAGameMakesItUpcoming() async throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        var draft = ItemDraft(section: .videogames)
        draft.title = "Announced"
        draft.yearText = "TBA"
        let item = try await draft.makeItem(section: .videogames, coverStore: store)
        #expect(item.status == .upcoming)
    }

    @Test(arguments: [false, true])
    func applyToDeletedItemThrowsAndLeavesNoFiles(deletionSaved: Bool) async throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let container = try CatalogStore.makeContainer(inMemory: true)
        let item = try inserted(CatalogItem(section: .books, title: "Dune"), in: container)
        var draft = ItemDraft(item: item)
        draft.pendingCoverData = makePNG()
        container.mainContext.delete(item)
        if deletionSaved { try container.mainContext.save() }

        await #expect(throws: ItemGone.self) {
            try await draft.apply(to: item, coverStore: store)
        }
        #expect(fileCount(in: dir) == 0)
    }

    @Test func alertMessagesAreReadable() {
        #expect(CoverError.notAnImage.localizedDescription == "Couldn't use this image.")
        let errors: [any Error] = [CoverError.notAnImage, CoverError.writeFailed, CoverError.invalidName,
                                   ItemGone(), InvalidDraft(message: "Title is required")]
        for error in errors {
            let text = error.localizedDescription
            #expect(!text.contains("CoverError") && !text.contains("ContentManager"), "\(text)")
        }
    }

    @Test func removingAnItemDeletesItAndItsCoverFiles() async throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        var draft = ItemDraft(section: .books)
        draft.title = "Dune"
        draft.pendingCoverData = makePNG()
        let item = try await draft.makeItem(section: .books, coverStore: store)
        let container = try CatalogStore.makeContainer(inMemory: true)
        _ = try inserted(item, in: container)
        let cover = try #require(item.coverFileName)

        try item.removeFromCatalog(coverStore: store)

        #expect(try container.mainContext.fetchCount(FetchDescriptor<CatalogItem>()) == 0)
        #expect(hasNoFiles(cover, in: store))
        // A second removal of the same item has nothing left to do.
        try item.removeFromCatalog(coverStore: store)
    }

    @Test func unreadableCoverLeavesItemUntouched() async throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let container = try CatalogStore.makeContainer(inMemory: true)
        let item = try inserted(CatalogItem(section: .books, title: "Dune"), in: container)
        var draft = ItemDraft(item: item)
        draft.title = "Changed"
        draft.pendingCoverData = Data("hello".utf8)
        await #expect(throws: CoverError.notAnImage) {
            try await draft.apply(to: item, coverStore: store)
        }
        #expect(item.title == "Dune")
    }

    @Test func releaseDateRoundTripsAndSetsTheYear() async throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let day = ReleaseDay(year: 2027, month: 12, day: 18)!
        var draft = ItemDraft(section: .movies, status: .upcoming)
        draft.title = "Example Movie"
        draft.yearText = "TBA"
        draft.setReleaseDay(day)
        #expect(draft.yearText == "2027")

        let item = try await draft.makeItem(section: .movies, coverStore: store)

        #expect(item.releaseDay == day)
        #expect(item.year == .year(2027))
        #expect(ItemDraft(item: item).releaseDay == day)

        // Removing it in the editor removes the stored day.
        let container = try CatalogStore.makeContainer(inMemory: true)
        _ = try inserted(item, in: container)
        var edit = ItemDraft(item: item)
        edit.releaseDay = nil
        try await edit.apply(to: item, coverStore: store)
        #expect(item.releaseDay == nil)
        #expect(item.year == .year(2027))
    }

    /// A date in the current year must not turn an untouched Upcoming into the released status,
    /// which would hide the date again.
    @Test func settingAReleaseDateKeepsTheStatusUpcoming() {
        var draft = ItemDraft(section: .movies)
        draft.yearText = "TBA"
        #expect(draft.status == .upcoming)
        draft.setReleaseDay(ReleaseDay(year: 2000, month: 1, day: 2)!)
        #expect(draft.status == .upcoming)
        #expect(draft.yearText == "2000")
    }

    @Test func releaseDateIsKeptWhenTheStatusIsNoLongerUpcoming() async throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let day = ReleaseDay(year: 2027, month: 12, day: 18)!
        let container = try CatalogStore.makeContainer(inMemory: true)
        let item = CatalogItem(section: .movies, title: "Example Movie")
        item.status = .upcoming
        item.releaseDay = day
        _ = try inserted(item, in: container)

        var draft = ItemDraft(item: item)
        draft.status = .watched
        draft.yearText = "2026"
        try await draft.apply(to: item, coverStore: store)

        #expect(item.releaseDay == day)
        #expect(item.year == .year(2026))
    }

    // MARK: Changes made while the editor is open

    @Test func aStatusMovedWhileEditingIsNotUndone() async throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let container = try CatalogStore.makeContainer(inMemory: true)
        let item = CatalogItem(section: .movies, title: "Example Movie")
        item.status = .upcoming
        item.releaseDay = ReleaseDay(year: 2026, month: 12, day: 18)
        item.year = .year(2026)
        _ = try inserted(item, in: container)

        var draft = ItemDraft(item: item)
        // The release check moves it while the editor is open.
        item.status = .didntWatch
        draft.notes = "Seen the trailer"
        try await draft.apply(to: item, coverStore: store)

        #expect(item.status == .didntWatch)
        #expect(item.notes == "Seen the trailer")
        #expect(item.releaseDay == ReleaseDay(year: 2026, month: 12, day: 18))
    }

    @Test func aReleaseDayRefreshedWhileEditingSurvives() async throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let container = try CatalogStore.makeContainer(inMemory: true)
        let item = CatalogItem(section: .movies, title: "Example Movie")
        item.status = .upcoming
        item.releaseDay = ReleaseDay(year: 2027, month: 12, day: 18)
        item.year = .year(2027)
        _ = try inserted(item, in: container)

        var draft = ItemDraft(item: item)
        let refreshed = ReleaseDay(year: 2028, month: 3, day: 4)
        item.releaseDay = refreshed
        item.year = .year(2028)
        draft.notes = "Delayed"
        try await draft.apply(to: item, coverStore: store)

        #expect(item.status == .upcoming)
        #expect(item.releaseDay == refreshed)
        #expect(item.year == .year(2028))
    }

    @Test func aShowMovedBySyncWhileEditingKeepsItsStatus() async throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let container = try CatalogStore.makeContainer(inMemory: true)
        let show = makeShow(container.mainContext, status: .upcoming, episodes: makeSeason(1, count: 3, aired: 1))
        try container.mainContext.save()

        var draft = ItemDraft(item: show)
        show.status = .didntWatch
        draft.notes = "Premiered"
        let followUp = try await draft.apply(to: show, coverStore: store, today: tvToday)

        #expect(followUp == .none)
        #expect(show.status == .didntWatch)
        #expect(show.notes == "Premiered")
    }

    @Test func whatTheUserChangesIsStillWritten() async throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let container = try CatalogStore.makeContainer(inMemory: true)
        let item = CatalogItem(section: .movies, title: "Example Movie")
        item.status = .upcoming
        item.releaseDay = ReleaseDay(year: 2027, month: 12, day: 18)
        item.year = .year(2027)
        _ = try inserted(item, in: container)

        // A day picked by the user, with its year.
        var draft = ItemDraft(item: item)
        let picked = ReleaseDay(year: 2028, month: 5, day: 6)!
        draft.setReleaseDay(picked)
        try await draft.apply(to: item, coverStore: store)
        #expect(item.releaseDay == picked)
        #expect(item.year == .year(2028))
        #expect(item.status == .upcoming)

        // A status picked by the user.
        var other = ItemDraft(item: item)
        other.status = .watched
        try await other.apply(to: item, coverStore: store)
        #expect(item.status == .watched)
    }

    @Test func savingATVShowAsWatchedTicksTheAiredEpisodes() async throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let container = try CatalogStore.makeContainer(inMemory: true)
        let show = makeShow(container.mainContext, episodes: makeSeason(1, count: 3, aired: 2))
        try container.mainContext.save()

        var draft = ItemDraft(item: show)
        draft.status = .watched
        let followUp = try await draft.apply(to: show, coverStore: store, today: tvToday)

        #expect(followUp == .none)
        let stored = try #require(try ModelContext(container).fetch(FetchDescriptor<CatalogItem>()).first)
        #expect(stored.status == .watched)
        #expect(watchedCodes(stored) == ["S01E01", "S01E02"])
    }

    @Test func savingATVShowAsDidntWatchAsksAboutTheTicks() async throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let container = try CatalogStore.makeContainer(inMemory: true)
        let show = makeShow(container.mainContext, episodes: makeSeason(1, count: 3, aired: 2, watched: 1))
        try container.mainContext.save()

        var draft = ItemDraft(item: show)
        draft.status = .didntWatch
        let followUp = try await draft.apply(to: show, coverStore: store, today: tvToday)

        #expect(followUp == .askToClearTicks)
        #expect(show.status == .didntWatch)
        #expect(watchedCodes(show) == ["S01E01"])
    }

    @Test func savingATVShowWithItsStatusUnchangedTicksNothing() async throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let container = try CatalogStore.makeContainer(inMemory: true)
        let show = makeShow(container.mainContext, status: .watched,
                            episodes: makeSeason(1, count: 3, aired: 2))
        try container.mainContext.save()

        var draft = ItemDraft(item: show)
        draft.title = "Example Show"
        let followUp = try await draft.apply(to: show, coverStore: store, today: tvToday)

        #expect(followUp == .none)
        #expect(show.title == "Example Show")
        #expect(watchedCodes(show).isEmpty)
    }
}
