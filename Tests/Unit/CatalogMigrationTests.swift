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
        #expect(item.episodes.isEmpty)
        #expect(item.releaseDateISO == nil)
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

/// Every stored value of a V2 item, in order, to compare before and after the migration.
@MainActor private func v2Values(_ i: CatalogSchemaV2.CatalogItem) -> [String] {
    let values: [Any] = [
        i.id, i.sectionRaw, i.title, i.yearValue as Any, i.yearIsTBA, i.statusRaw, i.notes, i.dateAdded,
        i.coverFileName as Any, i.authors, i.series, i.volume, i.language, i.directors, i.actors, i.platform,
        i.regionRaw as Any, i.tmdbID as Any, i.imdbID as Any, i.tvmazeID as Any, i.igdbID as Any, i.isbn as Any,
        i.tvNextEpisode as Any, i.tvAllAiredWatched,
    ]
    return values.map { String(describing: $0) }
}

/// The same values, read through the current schema.
@MainActor private func migratedValues(_ i: CatalogItem) -> [String] {
    let values: [Any] = [
        i.id, i.sectionRaw, i.title, i.yearValue as Any, i.yearIsTBA, i.statusRaw, i.notes, i.dateAdded,
        i.coverFileName as Any, i.authors, i.series, i.volume, i.language, i.directors, i.actors, i.platform,
        i.regionRaw as Any, i.tmdbID as Any, i.imdbID as Any, i.tvmazeID as Any, i.igdbID as Any, i.isbn as Any,
        i.tvNextEpisode as Any, i.tvAllAiredWatched,
    ]
    return values.map { String(describing: $0) }
}

private struct IssueValues: Equatable {
    let id: UUID, kind: String, title: String, detail: String, createdAt: Date
}

/// Writes a store the way version 0.3 did: the V2 schema, without the V3 models.
@MainActor private func writeV2Store(at url: URL) throws -> ([String], IssueValues) {
    let schema = Schema(versionedSchema: CatalogSchemaV2.self)
    let config = ModelConfiguration(CatalogStore.storeName, schema: schema, url: url, cloudKitDatabase: .none)
    let container = try ModelContainer(for: schema, configurations: [config])

    // Every property differs from its default, so that a default cannot pass for it.
    let show = CatalogSchemaV2.CatalogItem(section: .tvShows, title: "Sample Show")
    show.year = .year(2021)
    show.status = .watching
    show.notes = "Note"
    show.dateAdded = Date(timeIntervalSince1970: 1_500_000_000)
    show.coverFileName = "cover.jpg"
    show.authors = ["An Author"]
    show.series = "Series"
    show.volume = "2"
    show.language = "English"
    show.directors = ["A Director", "Another Director"]
    show.actors = ["An Actor"]
    show.platform = "Platform"
    show.region = .pal
    show.tmdbID = 11
    show.imdbID = "tt22"
    show.tvmazeID = 33
    show.igdbID = 44
    show.isbn = "55"
    show.tvNextEpisode = "S01E18"
    show.tvAllAiredWatched = false
    let issue = CatalogSchemaV2.CatalogIssue(kind: "unmatched", title: "Sample Show", detail: "No match")
    issue.createdAt = Date(timeIntervalSince1970: 1_600_000_000)
    container.mainContext.insert(show)
    container.mainContext.insert(issue)
    try container.mainContext.save()
    return (v2Values(show), IssueValues(id: issue.id, kind: issue.kind, title: issue.title, detail: issue.detail,
                                        createdAt: issue.createdAt))
}

@MainActor @Test func versionTwoStoreMigratesEverything() throws {
    let dir = try makeDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appendingPathComponent("ContentManager.store")
    let (writtenShow, writtenIssue) = try writeV2Store(at: url)

    let container = try CatalogStore.makeContainer(inMemory: false, url: url)
    let items = try container.mainContext.fetch(FetchDescriptor<CatalogItem>())
    #expect(items.count == 1)
    let show = try #require(items.first)
    #expect(migratedValues(show) == writtenShow)
    #expect(show.status == .watching)
    #expect(show.region == .pal)
    #expect(show.episodes.isEmpty)
    #expect(show.releaseDateISO == nil)
    #expect(show.releaseDay == nil)
    #expect(show.tvShowStatus == nil)
    #expect(show.tvRuntime == nil)
    #expect(show.tvNetwork == nil)
    #expect(show.tvmazeUpdated == nil)
    #expect(show.releaseCheckedAt == nil)
    #expect(try container.mainContext.fetchCount(FetchDescriptor<TVEpisode>()) == 0)

    let issues = try container.mainContext.fetch(FetchDescriptor<CatalogIssue>())
    #expect(issues.count == 1)
    let issue = try #require(issues.first)
    #expect(IssueValues(id: issue.id, kind: issue.kind, title: issue.title, detail: issue.detail,
                        createdAt: issue.createdAt) == writtenIssue)
    #expect(issue.itemID == nil)
    #expect(issue.concerns(show))

    // The migrated store opens again, and keeps what is added to it.
    let episode = TVEpisode(season: 1, number: 18, title: "Episode 18")
    container.mainContext.insert(episode)
    episode.show = show
    show.releaseDay = ReleaseDay(iso: "2027-12-18")
    try container.mainContext.save()
    let reopened = ModelContext(try CatalogStore.makeContainer(inMemory: false, url: url))
    let again = try #require(try reopened.fetch(FetchDescriptor<CatalogItem>()).first)
    #expect(again.episodes.map(\.code) == [EpisodeCode(season: 1, number: 18)])
    #expect(again.releaseDateISO == "2027-12-18")
}
