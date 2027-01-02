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

    @Test func aSearchResultFillsOnlyTheTitleAndYear() {
        let result = SearchResult(
            id: "tmdb:9", title: "Sample Movie", year: .year(2011), releaseDay: nil,
            coverURL: URL(string: "https://example.com/cover.jpg"), platforms: ["PS5"],
            ids: OnlineIDs(tmdb: 9), regionalTitles: [:])
        let today = ReleaseDay(year: 2027, month: 1, day: 2)!

        let draft = ItemDraft(section: .movies, status: .watched, prefill: result, today: today)
        var expected = ItemDraft(section: .movies, status: .watched)
        expected.title = "Sample Movie"
        expected.yearText = "2011"
        #expect(draft == expected)

        // Without a status the year decides, as when typed.
        var typed = ItemDraft(section: .videogames)
        typed.title = "Sample Movie"
        typed.yearText = "2011"
        #expect(ItemDraft(section: .videogames, prefill: result, today: today) == typed)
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
