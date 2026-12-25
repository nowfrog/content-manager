import Foundation
import SwiftData
import Testing
@testable import ContentManager

private func makeDirectory() throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

private struct Written: Equatable {
    let id: UUID
    let dateAdded: Date
    let status: ItemStatus
}

/// Writes a store the way version 0.2.0 did: the V1 schema, without the V2 models.
@MainActor private func writeV1Store(at url: URL) throws -> [Written] {
    let schema = Schema(versionedSchema: CatalogSchemaV1.self)
    let config = ModelConfiguration(CatalogStore.storeName, schema: schema, url: url, cloudKitDatabase: .none)
    let container = try ModelContainer(for: schema, configurations: [config])

    let book = CatalogSchemaV1.CatalogItem(section: .books, title: "First")
    book.authors = ["A"]
    book.year = .year(1999)
    book.notes = "Note"
    book.coverFileName = "cover.jpg"
    let game = CatalogSchemaV1.CatalogItem(section: .videogames, title: "Second")
    game.platform = "P"
    game.region = .japan
    game.year = .tba
    // Neither a new item's date nor its status, so that a default cannot pass for them.
    book.dateAdded = Date(timeIntervalSince1970: 1_500_000_000)
    book.status = .read
    game.dateAdded = Date(timeIntervalSince1970: 1_600_000_000)
    game.status = .played
    container.mainContext.insert(book)
    container.mainContext.insert(game)
    try container.mainContext.save()
    return [book, game].map { Written(id: $0.id, dateAdded: $0.dateAdded, status: $0.status) }
}

@MainActor @Test func versionOneStoreMigratesWithItsItems() throws {
    let dir = try makeDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appendingPathComponent("ContentManager.store")
    let written = try writeV1Store(at: url)

    let container = try CatalogStore.makeContainer(inMemory: false, url: url)
    let items = try container.mainContext.fetch(FetchDescriptor<CatalogItem>(sortBy: [SortDescriptor(\.title)]))
    #expect(items.map(\.title) == ["First", "Second"])
    #expect(items.map { Written(id: $0.id, dateAdded: $0.dateAdded, status: $0.status) } == written)
    let book = try #require(items.first)
    let game = try #require(items.last)
    #expect(book.section == .books)
    #expect(book.authors == ["A"])
    #expect(book.year == .year(1999))
    #expect(book.notes == "Note")
    #expect(book.coverFileName == "cover.jpg")
    #expect(game.section == .videogames)
    #expect(game.platform == "P")
    #expect(game.region == .japan)
    #expect(game.year == .tba)
    for item in items {
        #expect(item.tmdbID == nil)
        #expect(item.imdbID == nil)
        #expect(item.tvmazeID == nil)
        #expect(item.igdbID == nil)
        #expect(item.isbn == nil)
        #expect(item.tvNextEpisode == nil)
        #expect(item.tvAllAiredWatched == false)
    }
    #expect(try container.mainContext.fetchCount(FetchDescriptor<CatalogIssue>()) == 0)
}

@MainActor @Test func issuesAndExternalIDsPersist() throws {
    let dir = try makeDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appendingPathComponent("ContentManager.store")
    do {
        let container = try CatalogStore.makeContainer(inMemory: false, url: url)
        let show = CatalogItem(section: .tvShows, title: "Show")
        show.tmdbID = 1
        show.imdbID = "tt2"
        show.tvmazeID = 3
        show.igdbID = 4
        show.isbn = "5"
        show.tvNextEpisode = "S01E18"
        show.tvAllAiredWatched = true
        container.mainContext.insert(show)
        container.mainContext.insert(CatalogIssue(kind: "unmatched", title: "Show", detail: "No match"))
        try container.mainContext.save()
    }
    let context = ModelContext(try CatalogStore.makeContainer(inMemory: false, url: url))
    let show = try #require(try context.fetch(FetchDescriptor<CatalogItem>()).first)
    #expect(show.tmdbID == 1)
    #expect(show.imdbID == "tt2")
    #expect(show.tvmazeID == 3)
    #expect(show.igdbID == 4)
    #expect(show.isbn == "5")
    #expect(show.tvNextEpisode == "S01E18")
    #expect(show.tvAllAiredWatched)
    let issues = try context.fetch(FetchDescriptor<CatalogIssue>())
    #expect(issues.count == 1)
    #expect(issues.first?.kind == "unmatched")
    #expect(issues.first?.title == "Show")
    #expect(issues.first?.detail == "No match")
}
