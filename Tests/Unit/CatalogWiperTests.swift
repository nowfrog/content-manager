import Foundation
import SwiftData
import Testing
import UIKit
@testable import ContentManager

@MainActor private func makePNG() -> Data {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let size = CGSize(width: 40, height: 60)
    return UIGraphicsImageRenderer(size: size, format: format).pngData { context in
        UIColor.red.setFill()
        context.fill(CGRect(origin: .zero, size: size))
    }
}

/// An in-memory catalog with its own covers directory.
@MainActor private struct Fixture {
    let container: ModelContainer
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    var context: ModelContext { container.mainContext }
    var store: CoverStore { CoverStore(directory: directory) }

    init() throws {
        container = try CatalogStore.makeContainer(inMemory: true)
    }

    func item(_ section: CatalogSection, _ title: String, cover: Bool = false) throws -> CatalogItem {
        let item = CatalogItem(section: section, title: title)
        if cover { item.coverFileName = try store.save(imageData: makePNG()) }
        context.insert(item)
        return item
    }

    func issue(_ title: String, itemID: UUID? = nil) {
        context.insert(CatalogIssue(kind: "import", title: title, detail: "Fixture detail", itemID: itemID))
    }

    func titles() throws -> Set<String> {
        Set(try context.fetch(FetchDescriptor<CatalogItem>()).map(\.title))
    }

    func issueTitles() throws -> Set<String> {
        Set(try context.fetch(FetchDescriptor<CatalogIssue>()).map(\.title))
    }

    func episodeCount() throws -> Int {
        try context.fetchCount(FetchDescriptor<TVEpisode>())
    }

    /// How many of the cover's two files are on disk.
    func files(of name: String) -> Int {
        [false, true].filter { thumbnail in
            store.url(for: name, thumbnail: thumbnail).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        }.count
    }

    func remove() { try? FileManager.default.removeItem(at: directory) }
}

private struct SaveFailed: Error {}

@MainActor
struct CatalogWiperTests {
    @Test func deletesOnlyTheChosenSectionsWithCoversEpisodesAndIssues() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let comic = try fixture.item(.comics, "Sample Comic", cover: true)
        let show = try fixture.item(.tvShows, "Sample Show", cover: true)
        let episode = TVEpisode(season: 1, number: 1, title: "Episode 1")
        fixture.context.insert(episode)
        episode.show = show
        let book = try fixture.item(.books, "Sample Book", cover: true)
        fixture.issue("Linked comic issue", itemID: comic.id)
        fixture.issue("Sample Show")
        fixture.issue("Linked book issue", itemID: book.id)
        fixture.issue("Unrelated issue")
        try fixture.context.save()
        let deleted = try [#require(comic.coverFileName), #require(show.coverFileName)]
        let kept = try #require(book.coverFileName)

        let count = try CatalogWiper.delete(sections: [.comics, .tvShows], context: fixture.context,
                                            coverStore: fixture.store)

        #expect(count == 2)
        #expect(try fixture.titles() == ["Sample Book"])
        #expect(try fixture.episodeCount() == 0)
        #expect(try fixture.issueTitles() == ["Linked book issue", "Unrelated issue"])
        #expect(deleted.map { fixture.files(of: $0) } == [0, 0])
        #expect(fixture.files(of: kept) == 2)
        #expect(!fixture.context.hasChanges)
    }

    @Test func legacyIssueWithoutItemIDGoesByTitle() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        _ = try fixture.item(.comics, "Café Sample")
        let book = try fixture.item(.books, "Other Sample")
        fixture.issue("CAFE sample")
        // Linked to another item, so its title does not matter.
        fixture.issue("Café Sample", itemID: book.id)
        try fixture.context.save()

        _ = try CatalogWiper.delete(sections: [.comics], context: fixture.context, coverStore: fixture.store)

        #expect(try fixture.issueTitles() == ["Café Sample"])
    }

    @Test func aFailedSaveKeepsEverything() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let show = try fixture.item(.tvShows, "Sample Show", cover: true)
        let episode = TVEpisode(season: 1, number: 1, title: "Episode 1")
        fixture.context.insert(episode)
        episode.show = show
        fixture.issue("Sample Show")
        try fixture.context.save()
        let cover = try #require(show.coverFileName)

        #expect(throws: SaveFailed.self) {
            try CatalogWiper.delete(sections: [.tvShows], context: fixture.context, coverStore: fixture.store,
                                    save: { _ in throw SaveFailed() })
        }

        #expect(try fixture.titles() == ["Sample Show"])
        #expect(try fixture.episodeCount() == 1)
        #expect(try fixture.issueTitles() == ["Sample Show"])
        #expect(fixture.files(of: cover) == 2)
        #expect(!fixture.context.hasChanges)
    }

    @Test func deletingOneItemDeletesItsIssues() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let comic = try fixture.item(.comics, "Sample Comic")
        let book = try fixture.item(.books, "Sample Book")
        fixture.issue("Linked comic issue", itemID: comic.id)
        fixture.issue("sample comic")
        fixture.issue("Linked book issue", itemID: book.id)
        try fixture.context.save()

        try comic.removeFromCatalog(coverStore: fixture.store)

        #expect(try fixture.titles() == ["Sample Book"])
        #expect(try fixture.issueTitles() == ["Linked book issue"])
    }

    @Test func aTitleSharedWithASurvivingItemKeepsItsLegacyIssue() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let comic = try fixture.item(.comics, "Sample Twin")
        _ = try fixture.item(.books, "Sample Twin")
        fixture.issue("sample twin")
        fixture.issue("Linked comic issue", itemID: comic.id)
        try fixture.context.save()

        _ = try CatalogWiper.delete(sections: [.comics], context: fixture.context, coverStore: fixture.store)

        #expect(try fixture.issueTitles() == ["sample twin"])
    }

    @Test func aLegacyIssueGoesWhenEveryItemWithItsTitleGoes() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        _ = try fixture.item(.comics, "Sample Twin")
        _ = try fixture.item(.books, "Sample Twin")
        fixture.issue("sample twin")
        try fixture.context.save()

        _ = try CatalogWiper.delete(sections: [.comics, .books], context: fixture.context,
                                    coverStore: fixture.store)

        #expect(try fixture.issueTitles() == [])
    }

    @Test func deletingOneOfTwoItemsWithATitleKeepsItsLegacyIssue() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let comic = try fixture.item(.comics, "Sample Twin")
        let book = try fixture.item(.books, "Sample Twin")
        fixture.issue("sample twin")
        try fixture.context.save()

        try comic.removeFromCatalog(coverStore: fixture.store)
        #expect(try fixture.issueTitles() == ["sample twin"])

        try book.removeFromCatalog(coverStore: fixture.store)
        #expect(try fixture.issueTitles() == [])
    }

    @Test(arguments: [(0, "Delete 0 items?", "Delete 0 Items"),
                      (1, "Delete 1 item?", "Delete 1 Item"),
                      (2, "Delete 2 items?", "Delete 2 Items")])
    func theConfirmationCountsItems(count: Int, title: String, button: String) {
        #expect(DeleteContentText.title(count) == title)
        #expect(DeleteContentText.button(count) == button)
    }
}
