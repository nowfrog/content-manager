import Foundation
import ImageIO
import SwiftData
import Testing
import UIKit
import UniformTypeIdentifiers
import ZIPFoundation
@testable import ContentManager

private let added = Date(timeIntervalSince1970: 1_600_000_000)

private func archived(_ title: String, id: UUID = UUID(), section: String = "books", year: ItemYear = .year(2000),
                      status: String = "read", platform: String = "", volume: String = "",
                      cover: String? = nil) -> ArchivedItem {
    ArchivedItem(id: id, section: section, title: title, year: year, status: status, notes: "", dateAdded: added,
                 cover: cover.map { "covers/\(id.uuidString).\($0)" }, authors: [], series: "", volume: volume,
                 language: "", directors: [], actors: [], platform: platform,
                 externalIDs: ArchivedItem.ExternalIDs())
}

/// A zip with the given entries, in a temporary file.
private func makeZip(_ entries: [(path: String, data: Data)]) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).zip")
    let archive = try Archive(url: url, accessMode: .create)
    for (path, data) in entries {
        try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count),
                             compressionMethod: .deflate) { position, size in
            data.subdata(in: Int(position)..<Int(position) + size)
        }
    }
    return url
}

private func catalogData(_ items: [ArchivedItem], issues: [ArchivedIssue] = [], version: Int = CatalogArchive.currentVersion) throws -> Data {
    try CatalogArchive(format: CatalogArchive.formatName, version: version, exportedAt: added,
                       items: items, issues: issues).encoded()
}

/// A reader of an export with these items. `covers` holds the bytes of the entries that exist.
private func reader(_ items: [ArchivedItem], issues: [ArchivedIssue] = [],
                    covers: [String: Data] = [:]) throws -> ArchiveReader {
    let url = try makeZip([("catalog.json", catalogData(items, issues: issues))]
                          + covers.map { ($0.key, $0.value) })
    // The reader keeps the file open, so it can go at once.
    defer { try? FileManager.default.removeItem(at: url) }
    return try ArchiveReader(url: url)
}

@MainActor private func image(type: UTType) throws -> Data {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let size = CGSize(width: 40, height: 60)
    let picture = UIGraphicsImageRenderer(size: size, format: format).image { context in
        UIColor.red.setFill()
        context.fill(CGRect(origin: .zero, size: size))
    }
    let output = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, try #require(picture.cgImage), nil)
    try #require(CGImageDestinationFinalize(destination))
    return output as Data
}

/// An empty catalog with its own covers directory.
@MainActor private struct Fixture {
    let container: ModelContainer
    let covers: CoverStore
    let directory: URL

    init() throws {
        container = try CatalogStore.makeContainer(inMemory: true)
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        covers = CoverStore(directory: directory)
    }

    @discardableResult
    func run(_ reader: ArchiveReader, _ mode: ImportMode) async throws -> ImportSummary {
        try await CatalogImporter(context: ModelContext(container), coverStore: covers)
            .run(reader, mode: mode) { _ in }
    }

    /// Read from a new context, so that only what was saved shows.
    func items() throws -> [CatalogItem] {
        try ModelContext(container).fetch(FetchDescriptor<CatalogItem>(sortBy: [SortDescriptor(\.title)]))
    }

    func issues() throws -> [CatalogIssue] {
        try ModelContext(container).fetch(FetchDescriptor<CatalogIssue>(sortBy: [SortDescriptor(\.detail)]))
    }

    /// Every episode in the catalog, in season and number order.
    func episodes() throws -> [TVEpisode] {
        try ModelContext(container).fetch(FetchDescriptor<TVEpisode>(
            sortBy: [SortDescriptor(\.season), SortDescriptor(\.number)]))
    }

    func add(_ issue: CatalogIssue) throws {
        container.mainContext.insert(issue)
        try container.mainContext.save()
    }

    func files() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).sorted()
    }

    /// An item already in the catalog, with a cover.
    @discardableResult
    func seed(_ title: String, id: UUID = UUID(), section: CatalogSection = .books,
              year: ItemYear = .year(2000), platform: String = "", volume: String = "",
              cover: Bool = false) throws -> CatalogItem {
        let item = CatalogItem(section: section, title: title)
        item.id = id
        item.year = year
        item.platform = platform
        item.volume = volume
        if cover { item.coverFileName = try covers.save(imageData: image(type: .png)) }
        container.mainContext.insert(item)
        try container.mainContext.save()
        return item
    }

    func remove() { try? FileManager.default.removeItem(at: directory) }
}

private struct SaveFailed: Error {}

@MainActor @Test func importsEveryFieldAndReencodesCovers() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    var game = archived("Alpha", section: "videogames", year: .tba, status: "upcoming",
                        platform: "PC", cover: "png")
    game.notes = "Some notes"
    game.region = "pal"
    game.externalIDs.igdb = 7
    var show = archived("Beta", section: "tvShows", status: "watching", cover: "heic")
    show.directors = ["A Director"]
    show.actors = ["An Actor"]
    show.externalIDs.tmdb = 5
    show.tv = ArchivedItem.TVProgress(nextEpisode: "S01E02", allAiredWatched: false)
    let source = try reader([game, show], covers: [
        game.cover!: image(type: .png), show.cover!: image(type: .heic),
    ])

    var progress: [Double] = []
    let summary = try await CatalogImporter(context: ModelContext(fixture.container), coverStore: fixture.covers)
        .run(source, mode: .merge) { progress.append($0) }

    #expect(summary == ImportSummary(added: 2, duplicatesSkipped: 0, skipped: 0, coversAdded: 2, issues: 0))
    #expect(progress == [0.5, 1])
    let items = try fixture.items()
    try #require(items.count == 2)
    #expect(items[0].id == game.id)
    #expect(items[0].section == .videogames)
    #expect(items[0].year == .tba)
    #expect(items[0].status == .upcoming)
    #expect(items[0].notes == "Some notes")
    #expect(items[0].platform == "PC")
    #expect(items[0].region == .pal)
    #expect(items[0].igdbID == 7)
    #expect(items[0].dateAdded == added)
    #expect(items[1].directors == ["A Director"])
    #expect(items[1].actors == ["An Actor"])
    #expect(items[1].tmdbID == 5)
    #expect(items[1].tvNextEpisode == "S01E02")
    for item in items {
        let name = try #require(item.coverFileName)
        let url = try #require(fixture.covers.url(for: name, thumbnail: false))
        let stored = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        #expect(CGImageSourceGetType(stored) as String? == UTType.jpeg.identifier)
    }
}

@MainActor @Test func problemsBecomeIssues() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let odd = archived("Odd", status: "lost")
    let broken = archived("Broken", cover: "jpg")
    let untitled = archived("  ")
    let source = try reader([odd, broken, untitled],
                            issues: [ArchivedIssue(kind: "unmatched", title: "Other", detail: "Not found")],
                            covers: [broken.cover!: Data("not an image".utf8)])

    let summary = try await fixture.run(source, .merge)

    #expect(summary == ImportSummary(added: 2, duplicatesSkipped: 0, skipped: 1, coversAdded: 0, issues: 4))
    #expect(try fixture.items().map(\.coverFileName) == [nil, nil])
    #expect(fixture.files().isEmpty)
    let issues = try fixture.issues()
    #expect(issues.map(\.detail) == [
        "Couldn't use the cover of 'Broken'.",
        "Not found",
        "Skipped an item with no title",
        "Unknown status 'lost' for 'Odd' — set to Unread.",
    ])
    #expect(issues.map(\.kind) == ["import", "unmatched", "import", "import"])
    #expect(issues.map(\.itemID) == [broken.id, nil, nil, odd.id])
}

@MainActor @Test func mergingTheSameFileTwiceAddsNothing() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let book = archived("Alpha", cover: "png")
    let film = archived("Beta", section: "movies", status: "watched")
    let source = try reader([book, film], covers: [book.cover!: image(type: .png)])

    try await fixture.run(source, .merge)
    let files = fixture.files()
    let second = try await fixture.run(source, .merge)

    #expect(second == ImportSummary(added: 0, duplicatesSkipped: 2, skipped: 0, coversAdded: 0, issues: 0))
    #expect(try fixture.items().count == 2)
    #expect(fixture.files() == files)
}

@MainActor @Test func mergeSkipsOnlyRealDuplicates() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let id = UUID()
    try fixture.seed("Old name", id: id)
    try fixture.seed("Café  Noir")
    try fixture.seed("Game", section: .videogames, platform: "PC")
    let source = try reader([
        archived("New name", id: id),
        archived(" cafe noir "),
        archived("Cafe Noir", year: .year(2001)),
        archived("Cafe Noir", section: "comics"),
        archived("game", section: "videogames", status: "played", platform: "pc"),
        archived("Game", section: "videogames", status: "played", platform: "Switch"),
    ])

    let summary = try await fixture.run(source, .merge)

    #expect(summary.added == 3)
    #expect(summary.duplicatesSkipped == 3)
    #expect(try fixture.items().count == 6)
    #expect(try fixture.items().contains { $0.title == "Old name" })
}

@MainActor @Test func mergeKeepsAnotherVolumeWithTheSameTitleAndYear() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    try fixture.seed("Saga", section: .comics, volume: "1")

    let summary = try await fixture.run(reader([archived("Saga", section: "comics", volume: "2")]), .merge)

    #expect(summary.added == 1)
    #expect(summary.duplicatesSkipped == 0)
    #expect(try fixture.items().map(\.volume).sorted() == ["1", "2"])
}

@MainActor @Test func mergeSkipsTheSameOrAnUnknownVolume() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    try fixture.seed("Saga", section: .comics, volume: "One")
    try fixture.seed("Maus", section: .comics)
    let source = try reader([
        archived("saga", section: "comics", volume: " one "),
        archived("Saga", section: "comics"),
        archived("Maus", section: "comics", volume: "2"),
    ])

    let summary = try await fixture.run(source, .merge)

    #expect(summary.added == 0)
    #expect(summary.duplicatesSkipped == 3)
}

@MainActor @Test func replaceRemovesTheOldCatalogAndItsCovers() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let id = UUID()
    let kept = try fixture.seed("Before", id: id, cover: true)
    try fixture.seed("Gone", cover: true)
    let book = archived("After", id: id)
    let film = archived("New", section: "movies", status: "watched", cover: "png")
    let source = try reader([book, film], covers: [film.cover!: image(type: .png)])

    let summary = try await fixture.run(source, .replace)

    #expect(summary == ImportSummary(added: 2, duplicatesSkipped: 0, skipped: 0, coversAdded: 1, issues: 0))
    #expect(try fixture.items().map(\.title) == ["After", "New"])
    #expect(try fixture.items().map(\.id) == [book.id, film.id])
    // The cover and thumbnail of the new film, and nothing of the old items.
    #expect(fixture.files().count == 2)
    // What the UI reads.
    let main = try fixture.container.mainContext.fetch(
        FetchDescriptor<CatalogItem>(sortBy: [SortDescriptor(\.title)]))
    #expect(main.map(\.title) == ["After", "New"])
    #expect(kept.title == "After")
}

@MainActor @Test func aReplaceThatCannotReadACoverChangesNothing() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    try fixture.seed("Before", cover: true)
    let files = fixture.files()
    let first = archived("First", cover: "png")
    // The second cover is named but is not in the zip.
    let second = archived("Second", cover: "png")
    let source = try reader([first, second], covers: [first.cover!: image(type: .png)])

    await #expect {
        try await fixture.run(source, .replace)
    } throws: { error in
        error.localizedDescription == "Couldn't import the cover of 'Second'. Couldn't read this file."
    }

    #expect(try fixture.items().map(\.title) == ["Before"])
    #expect(fixture.files() == files)
}

@MainActor @Test func aReplaceThatCannotSaveChangesNothing() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let id = UUID()
    try fixture.seed("Before", id: id, cover: true)
    try fixture.seed("Also before")
    let files = fixture.files()
    let book = archived("After", id: id, cover: "png")
    let source = try reader([book], issues: [ArchivedIssue(kind: "import", title: "x", detail: "y")],
                            covers: [book.cover!: image(type: .png)])
    let context = ModelContext(fixture.container)
    let importer = CatalogImporter(context: context, coverStore: fixture.covers) { _ in throw SaveFailed() }

    await #expect(throws: SaveFailed.self) { try await importer.run(source, mode: .replace) { _ in } }

    #expect(!context.hasChanges)
    #expect(try fixture.items().map(\.title) == ["Also before", "Before"])
    #expect(try fixture.issues().isEmpty)
    #expect(fixture.files() == files)
}

@MainActor @Test func filesThatAreNotExportsChangeNothing() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    try fixture.seed("Before", cover: true)
    let files = fixture.files()
    let whole = try Data(contentsOf: makeZip([("catalog.json", catalogData([archived("New")]))]))
    let bad: [Data] = [
        Data("not a zip".utf8),
        try Data(contentsOf: makeZip([("readme.txt", Data("hello".utf8))])),
        try Data(contentsOf: makeZip([("catalog.json", catalogData([archived("New")], version: 3))])),
        Data(whole.dropLast(30)),
    ]

    for data in bad {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).zip")
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        await #expect(throws: ArchiveError.self) { try await fixture.run(ArchiveReader(url: url), .replace) }
    }

    #expect(try fixture.items().map(\.title) == ["Before"])
    #expect(fixture.files() == files)
}

@MainActor @Test func aCoverThatCannotBeStoredNamesItsItem() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    // A file where the covers directory goes: nothing can be written in it.
    try Data("x".utf8).write(to: fixture.directory)
    let book = archived("Alpha", cover: "png")
    let source = try reader([book], covers: [book.cover!: image(type: .png)])

    await #expect {
        try await fixture.run(source, .replace)
    } throws: { error in
        error.localizedDescription == "Couldn't import the cover of 'Alpha'. The cover couldn't be saved."
    }

    #expect(try fixture.items().isEmpty)
}

@MainActor @Test func importsEpisodesAndReleaseDates() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    var show = archived("Sample Show", section: "tvShows", status: "watching")
    show.releaseDate = "2027-12-18"
    show.show = ArchivedShow(status: "Running", runtime: 50, network: "Example Network", tvmazeUpdated: 123)
    show.episodes = [
        ArchivedEpisode(tvmazeID: 11, season: 1, number: 1, title: "Pilot", airDate: "2026-01-05", watched: true),
        ArchivedEpisode(season: 1, number: 2, title: "Second", watched: false),
    ]

    try await fixture.run(reader([show]), .merge)

    let item = try #require(try fixture.items().first)
    #expect(item.releaseDay == ReleaseDay(year: 2027, month: 12, day: 18))
    #expect(item.tvShowStatus == "Running")
    #expect(item.tvRuntime == 50)
    #expect(item.tvNetwork == "Example Network")
    #expect(item.tvmazeUpdated == 123)
    let episodes = try fixture.episodes()
    #expect(episodes.map(\.title) == ["Pilot", "Second"])
    #expect(episodes.map(\.tvmazeID) == [11, nil])
    #expect(episodes.map(\.airDateISO) == ["2026-01-05", nil])
    #expect(episodes.map(\.watched) == [true, false])
    #expect(episodes.map { $0.show?.id } == [show.id, show.id])
}

@MainActor @Test func replaceRewritesTheEpisodesOfAKeptItem() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    var show = archived("Sample Show", section: "tvShows", status: "watching")
    show.episodes = [
        ArchivedEpisode(season: 1, number: 1, title: "Old one", watched: false),
        ArchivedEpisode(season: 1, number: 2, title: "Old two", watched: false),
    ]
    try await fixture.run(reader([show]), .replace)

    show.episodes = [ArchivedEpisode(season: 1, number: 1, title: "New one", watched: true)]
    try await fixture.run(reader([show]), .replace)

    let episodes = try fixture.episodes()
    #expect(episodes.map(\.title) == ["New one"])
    #expect(episodes.map(\.watched) == [true])
    #expect(episodes.first?.show?.id == show.id)
}

/// A file as 0.3 wrote it: version 1, with none of the newer keys.
@MainActor @Test func replaceClearsImportAndUnmatchedIssuesButKeepsExportOnes() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    for kind in ["import", "unmatched", "export"] {
        try fixture.add(CatalogIssue(kind: kind, title: "Old", detail: "Old \(kind) issue"))
    }
    let catalog: [String: Any] = [
        "format": "content-manager-catalog", "version": 1, "exportedAt": "2026-12-25T10:00:00Z",
        "items": [["id": UUID().uuidString, "section": "tvShows", "title": "Sample Show", "status": "watching",
                   "dateAdded": "2026-12-25T10:00:00Z", "tv": ["nextEpisode": "S01E02"]]],
        "issues": [["kind": "unmatched", "title": "Sample Show", "detail": "New issue"]],
    ]
    let url = try makeZip([("catalog.json", JSONSerialization.data(withJSONObject: catalog))])
    defer { try? FileManager.default.removeItem(at: url) }

    let summary = try await fixture.run(ArchiveReader(url: url), .replace)

    #expect(summary == ImportSummary(added: 1, duplicatesSkipped: 0, skipped: 0, coversAdded: 0, issues: 1))
    #expect(try fixture.items().map(\.tvNextEpisode) == ["S01E02"])
    #expect(try fixture.episodes().isEmpty)
    #expect(try fixture.issues().map(\.detail) == ["New issue", "Old export issue"])
}

@MainActor @Test func mergeAddsNoDuplicateIssues() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    try fixture.add(CatalogIssue(kind: "unmatched", title: "Stored", detail: "Not found"))
    let stored = ArchivedIssue(kind: "unmatched", title: "Stored", detail: "Not found")
    let twice = ArchivedIssue(kind: "unmatched", title: "Twice", detail: "Not found")
    let otherKind = ArchivedIssue(kind: "import", title: "Twice", detail: "Not found")
    let source = try reader([archived("Odd", status: "lost")], issues: [stored, twice, twice, otherKind])

    let first = try await fixture.run(source, .merge)
    let count = try fixture.issues().count
    let second = try await fixture.run(source, .merge)

    #expect(first.issues == 3)
    #expect(count == 4)
    #expect(second.issues == 0)
    #expect(try fixture.issues().count == count)
}

@MainActor @Test func mergeStoresNoIssueAboutAnItemItSkips() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let sameID = UUID()
    try fixture.seed("Same id", id: sameID)
    try fixture.seed("Same work")
    // Both are duplicates, and both have a field the plan reports.
    let bySameID = archived("Same id", id: sameID, status: "lost")
    let byWork = archived("Same work", status: "lost")

    let summary = try await fixture.run(reader([bySameID, byWork]), .merge)

    #expect(summary == ImportSummary(added: 0, duplicatesSkipped: 2, skipped: 0, coversAdded: 0, issues: 0))
    #expect(try fixture.issues().isEmpty)
}

@MainActor @Test func anIssueOfTheFileNamesOnlyAnItemOfTheCatalog() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let storedID = UUID()
    try fixture.seed("Stored", id: storedID)
    try fixture.seed("Same work")
    let byWork = archived("Same work")
    let new = archived("New")
    func issue(_ detail: String, about id: UUID) -> ArchivedIssue {
        ArchivedIssue(kind: "unmatched", title: "Same work", detail: detail, itemID: id)
    }
    let source = try reader([byWork, new], issues: [
        issue("1 stored", about: storedID), issue("2 new", about: new.id),
        issue("3 skipped", about: byWork.id), issue("4 absent", about: UUID()),
    ])

    try await fixture.run(source, .merge)

    // Unlinked, an issue is matched by its title again.
    #expect(try fixture.issues().map(\.itemID) == [storedID, new.id, nil, nil])
}

@MainActor @Test func aRewrittenItemIsDueForAReleaseCheck() async throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let id = UUID()
    let seeded = try fixture.seed("Before", id: id)
    seeded.releaseCheckedAt = added
    try fixture.container.mainContext.save()

    try await fixture.run(reader([archived("After", id: id)]), .replace)

    let item = try #require(try fixture.items().first)
    #expect(item.title == "After")
    #expect(item.releaseCheckedAt == nil)
}

@Test func theResultIsSingularForOne() {
    let one = ImportSummary(added: 1, duplicatesSkipped: 1, skipped: 0, coversAdded: 0, issues: 1)
    #expect(one.title == "Imported 1 item")
    #expect(one.message == "1 duplicate skipped\n1 issue — see Settings › Issues")
}

@Test func theResultIsPluralOtherwise() {
    let two = ImportSummary(added: 0, duplicatesSkipped: 2, skipped: 0, coversAdded: 0, issues: 2)
    #expect(two.title == "Imported 0 items")
    #expect(two.message == "2 duplicates skipped\n2 issues — see Settings › Issues")
    #expect(ImportSummary(added: 2, duplicatesSkipped: 0, skipped: 0, coversAdded: 0, issues: 0).message.isEmpty)
}
