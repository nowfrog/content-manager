import Foundation
import SwiftData
import Testing
import UIKit
import ZIPFoundation
@testable import ContentManager

private let added = Date(timeIntervalSince1970: 1_600_000_000)

/// A catalog with its own covers directory, and a directory for what is exported from it.
@MainActor private struct Fixture {
    let container: ModelContainer
    let covers: CoverStore
    private let directory: URL
    let exports: URL

    init() throws {
        container = try CatalogStore.makeContainer(inMemory: true)
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        covers = CoverStore(directory: directory.appendingPathComponent("Covers", isDirectory: true))
        exports = directory.appendingPathComponent("Exports", isDirectory: true)
    }

    @discardableResult
    func add(_ title: String, section: CatalogSection = .books, date: Date = added, cover: Bool = false,
             configure: (CatalogItem) -> Void = { _ in }) throws -> CatalogItem {
        let item = CatalogItem(section: section, title: title)
        item.dateAdded = date
        if cover { item.coverFileName = try covers.save(imageData: picture()) }
        configure(item)
        container.mainContext.insert(item)
        try container.mainContext.save()
        return item
    }

    func addEpisode(to show: CatalogItem, season: Int, number: Int, title: String, airDate: String?,
                    watched: Bool, tvmazeID: Int? = nil) throws {
        let episode = TVEpisode(season: season, number: number, title: title, airDateISO: airDate,
                                watched: watched)
        episode.tvmazeID = tvmazeID
        container.mainContext.insert(episode)
        episode.show = show
        try container.mainContext.save()
    }

    private func picture() -> Data {
        let size = CGSize(width: 600, height: 900)
        return UIGraphicsImageRenderer(size: size).pngData { context in
            UIColor.red.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }

    func export() async throws -> URL {
        try await CatalogExporter().export(context: ModelContext(container), coverStore: covers, to: exports)
    }

    /// Replaces this catalog with the export's contents.
    func importReplacing(_ url: URL) async throws {
        _ = try await CatalogImporter(context: ModelContext(container), coverStore: covers)
            .run(ArchiveReader(url: url), mode: .replace) { _ in }
    }

    /// Read from a new context, so that only what was saved shows.
    func items() throws -> [CatalogItem] {
        try ModelContext(container).fetch(FetchDescriptor<CatalogItem>(sortBy: [SortDescriptor(\.dateAdded)]))
    }

    func issues() throws -> [CatalogIssue] {
        try ModelContext(container).fetch(FetchDescriptor<CatalogIssue>())
    }

    func remove() { try? FileManager.default.removeItem(at: directory) }
}

/// Everything an item holds, except the name of its cover file, which an import changes.
private struct Fields: Equatable {
    var id: UUID
    var section: String
    var title: String
    var year: ItemYear
    var status: String
    var notes: String
    var dateAdded: Date
    var hasCover: Bool
    var authors: [String]
    var series: String
    var volume: String
    var language: String
    var directors: [String]
    var actors: [String]
    var platform: String
    var region: String?
    var tmdbID: Int?
    var imdbID: String?
    var tvmazeID: Int?
    var igdbID: Int?
    var isbn: String?
    var tvNextEpisode: String?
    var tvAllAiredWatched: Bool
    var releaseDay: ReleaseDay?
    var tvShowStatus: String?
    var tvRuntime: Int?
    var tvNetwork: String?
    var tvmazeUpdated: Int?
    var episodes: [Episode]

    struct Episode: Equatable {
        var tvmazeID: Int?
        var season: Int
        var number: Int
        var title: String
        var airDate: String?
        var watched: Bool
    }

    @MainActor init(_ item: CatalogItem, covers: CoverStore) {
        id = item.id
        section = item.sectionRaw
        title = item.title
        year = item.year
        status = item.statusRaw
        notes = item.notes
        dateAdded = item.dateAdded
        hasCover = [false, true].allSatisfy { thumbnail in
            item.coverFileName.flatMap { covers.url(for: $0, thumbnail: thumbnail) }
                .map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        }
        authors = item.authors
        series = item.series
        volume = item.volume
        language = item.language
        directors = item.directors
        actors = item.actors
        platform = item.platform
        region = item.regionRaw
        tmdbID = item.tmdbID
        imdbID = item.imdbID
        tvmazeID = item.tvmazeID
        igdbID = item.igdbID
        isbn = item.isbn
        tvNextEpisode = item.tvNextEpisode
        tvAllAiredWatched = item.tvAllAiredWatched
        releaseDay = item.releaseDay
        tvShowStatus = item.tvShowStatus
        tvRuntime = item.tvRuntime
        tvNetwork = item.tvNetwork
        tvmazeUpdated = item.tvmazeUpdated
        episodes = item.episodes.sorted { ($0.season, $0.number) < ($1.season, $1.number) }.map {
            Episode(tvmazeID: $0.tvmazeID, season: $0.season, number: $0.number, title: $0.title,
                    airDate: $0.airDateISO, watched: $0.watched)
        }
    }
}

private func contents(of path: String, in url: URL) throws -> Data {
    let archive = try Archive(url: url, accessMode: .read)
    let entry = try #require(archive[path])
    var data = Data()
    _ = try archive.extract(entry) { data.append($0) }
    return data
}

@MainActor @Test func exportThenReplaceImportKeepsEveryField() async throws {
    let source = try Fixture()
    let target = try Fixture()
    defer { source.remove(); target.remove() }
    try source.add("A Book", date: added, cover: true) {
        $0.year = .year(1999)
        $0.status = .read
        $0.notes = "Some notes"
        $0.authors = ["First Author", "Second Author"]
        $0.series = "A Series"
        $0.volume = "2"
        $0.language = "English"
        $0.isbn = "9780000000000"
    }
    try source.add("A Movie", section: .movies, date: added.addingTimeInterval(10), cover: true) {
        $0.year = .year(2001)
        $0.status = .watched
        $0.directors = ["A Director"]
        $0.actors = ["An Actor"]
        $0.releaseDay = ReleaseDay(year: 2001, month: 12, day: 18)
        $0.tmdbID = 5
        $0.imdbID = "tt0000001"
    }
    let show = try source.add("A Show", section: .tvShows, date: added.addingTimeInterval(20)) {
        $0.status = .watching
        $0.tvmazeID = 9
        $0.tvNextEpisode = "S01E02"
        $0.tvShowStatus = "Running"
        $0.tvRuntime = 50
        $0.tvNetwork = "Example Network"
        $0.tvmazeUpdated = 1_700_000_000
    }
    // Added out of order.
    try source.addEpisode(to: show, season: 2, number: 1, title: "Return", airDate: nil, watched: false)
    try source.addEpisode(to: show, season: 1, number: 2, title: "Second", airDate: "2026-01-12", watched: false)
    try source.addEpisode(to: show, season: 1, number: 1, title: "Pilot", airDate: "2026-01-05", watched: true,
                          tvmazeID: 11)
    try source.add("Another Show", section: .tvShows, date: added.addingTimeInterval(30)) {
        $0.tvAllAiredWatched = true
    }
    try source.add("A Game", section: .videogames, date: added.addingTimeInterval(40)) {
        $0.year = .tba
        $0.status = .upcoming
        $0.platform = "PC"
        $0.region = .pal
        $0.igdbID = 7
    }
    // What the target had before must not survive.
    try target.add("Old Item")

    let url = try await source.export()
    let catalog = try ArchiveReader(url: url).catalog()
    #expect(catalog.version == 2)
    #expect(catalog.items[2].episodes.map(\.title) == ["Pilot", "Second", "Return"])
    #expect(catalog.items.map { $0.show == nil } == [true, true, false, true, true])
    try await target.importReplacing(url)

    let expected = try source.items().map { Fields($0, covers: source.covers) }
    let imported = try target.items().map { Fields($0, covers: target.covers) }
    #expect(expected.map(\.hasCover) == [true, true, false, false, false])
    #expect(imported == expected)
}

/// The file holds whole seconds, so items of the same second are told apart by one second each.
@MainActor @Test func itemsOfTheSameSecondKeepTheirOrder() async throws {
    let source = try Fixture()
    let target = try Fixture()
    defer { source.remove(); target.remove() }
    try source.add("Second", date: added.addingTimeInterval(0.5))
    try source.add("Third", date: added.addingTimeInterval(0.9))
    try source.add("First", date: added.addingTimeInterval(0.1))
    try source.add("Fourth", date: added.addingTimeInterval(1.5))

    try await target.importReplacing(source.export())

    let items = try target.items()
    #expect(items.map(\.title) == ["First", "Second", "Third", "Fourth"])
    #expect(items.map(\.dateAdded) == (0..<4).map { added.addingTimeInterval(Double($0)) })
}

@MainActor @Test func exportWritesADatedZipWithTheCatalogAndFullSizeCovers() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let later = try fixture.add("Later", date: added.addingTimeInterval(60))
    let earlier = try fixture.add("Earlier", cover: true)
    fixture.container.mainContext.insert(CatalogIssue(kind: "import", title: "A", detail: "An open issue"))
    try fixture.container.mainContext.save()

    let url = try await fixture.export()

    #expect(url.deletingLastPathComponent().lastPathComponent == "Exports")
    #expect(url.lastPathComponent.wholeMatch(of: /ContentManager-\d{4}-\d{2}-\d{2}\.zip/) != nil)
    let json = try contents(of: "catalog.json", in: url)
    let text = try #require(String(data: json, encoding: .utf8))
    // Pretty-printed with sorted keys: "exportedAt" comes before "format".
    #expect(text.hasPrefix("{\n  \"exportedAt\""))
    let catalog = try CatalogArchive.decode(from: json)
    #expect(catalog.items.map(\.id) == [earlier.id, later.id])
    #expect(catalog.items.map(\.cover) == ["covers/\(earlier.id.uuidString).jpg", nil])
    #expect(catalog.issues.isEmpty)
    let fileName = try #require(earlier.coverFileName)
    let stored = try #require(fixture.covers.url(for: fileName, thumbnail: false))
    let exported = try contents(of: "covers/\(earlier.id.uuidString).jpg", in: url)
    let original = try Data(contentsOf: stored)
    #expect(exported == original)

    // A second export of the day takes the place of the first.
    try fixture.add("Newest", date: added.addingTimeInterval(120))
    let again = try await fixture.export()
    #expect(again == url)
    let count = try ArchiveReader(url: again).catalog().items.count
    #expect(count == 3)
    let written = try FileManager.default.contentsOfDirectory(atPath: fixture.exports.path)
    #expect(written == [url.lastPathComponent])
}

@MainActor @Test func aMissingCoverFileIsReportedAndTheExportGoesOn() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let item = try fixture.add("Coverless", cover: true)
    let fileName = try #require(item.coverFileName)
    try fixture.covers.delete(fileName: fileName)

    var missing: [String] = []
    let exporter = CatalogExporter { missing.append($0) }
    let url = try await exporter.export(context: ModelContext(fixture.container),
                                        coverStore: fixture.covers, to: fixture.exports)
    _ = try await fixture.export()

    #expect(missing == ["Coverless"])
    let exportedCovers = try ArchiveReader(url: url).catalog().items.map(\.cover)
    #expect(exportedCovers == [nil])
    // Exporting again does not pile up issues.
    let issues = try fixture.issues()
    #expect(issues.map(\.kind) == ["export"])
    #expect(issues.map(\.detail) == ["Couldn't export the cover of 'Coverless'."])
}
