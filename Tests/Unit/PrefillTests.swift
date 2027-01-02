import Foundation
import SwiftData
import Testing
@testable import ContentManager

private func gameResult(title: String = "Example Game", regionalTitles: [GameRegion: String]) -> SearchResult {
    SearchResult(id: "igdb:7", title: title, year: .year(2012), releaseDay: nil, coverURL: nil,
                 platforms: ["Nintendo 3DS"], ids: OnlineIDs(igdb: 7), regionalTitles: regionalTitles)
}

private let externalIDsURL = "https://api.themoviedb.org/3/tv/92001/external_ids"

private func tmdbTV(_ fixture: String) -> (TMDBProvider, StubHTTPClient) {
    let http = StubHTTPClient([externalIDsURL: [.init(fixture: fixture)]])
    return (TMDBProvider(kind: .tv, token: "test-token", http: http), http)
}

// MARK: - Regional titles

@Test func ntscUUsesTheNorthAmericaTitle() {
    let result = gameResult(regionalTitles: [.ntsc: "Example Game: Americas", .pal: "Example Game: Europe"])
    let picked = RegionalTitle.title(for: .ntsc, result: result)
    #expect(picked.title == "Example Game: Americas")
    #expect(picked.warning == nil)
    // No region: the search title, without a warning.
    let none = RegionalTitle.title(for: nil, result: result)
    #expect(none.title == "Example Game")
    #expect(none.warning == nil)
}

@Test func ntscJAcceptsRomaji() {
    let result = gameResult(regionalTitles: [.japan: "Example Gēmu"])
    let picked = RegionalTitle.title(for: .japan, result: result)
    #expect(picked.title == "Example Gēmu")
    #expect(picked.warning == nil)
}

@Test func ntscJRejectsKanaWithTheExactWarning() {
    for japanese in ["エグザンプル", "例のゲーム", "Example ゲーム"] {
        let result = gameResult(regionalTitles: [.japan: japanese])
        let picked = RegionalTitle.title(for: .japan, result: result)
        #expect(picked.title == "Example Game", "\(japanese)")
        #expect(picked.warning == "No official title found for region NTSC-J — kept 'Example Game'. Tap to edit.")
    }
    // A region with no title of its own warns as well.
    let pal = RegionalTitle.title(for: .pal, result: gameResult(regionalTitles: [:]))
    #expect(pal.title == "Example Game")
    #expect(pal.warning == "No official title found for region PAL — kept 'Example Game'. Tap to edit.")
}

// MARK: - Duplicates

@MainActor @Test func gamesMatchOnlyOnTheSamePlatform() {
    let game = CatalogItem(section: .videogames, title: "Example Game")
    game.igdbID = 7
    game.platform = "Nintendo 3DS"
    let other = CatalogItem(section: .videogames, title: "Other Game")
    other.igdbID = 8
    other.platform = "3DS"

    let ids = OnlineIDs(igdb: 7)
    #expect(DuplicateCheck.match(section: .videogames, ids: ids, platform: "3DS", in: [other, game]) === game)
    #expect(DuplicateCheck.match(section: .videogames, ids: ids, platform: " nintendo 3ds ", in: [game]) === game)
    #expect(DuplicateCheck.match(section: .videogames, ids: ids, platform: "PS5", in: [game]) == nil)
    // A platform outside the list goes by its folded text.
    game.platform = "Example Console"
    #expect(DuplicateCheck.match(section: .videogames, ids: ids, platform: "example  console", in: [game]) === game)
    // No link, no duplicate.
    #expect(DuplicateCheck.match(section: .videogames, ids: OnlineIDs(), platform: "Example Console", in: [game]) == nil)
}

@MainActor @Test func moviesMatchByTMDB() {
    let movie = CatalogItem(section: .movies, title: "Sample Movie")
    movie.tmdbID = 9
    let show = CatalogItem(section: .tvShows, title: "Sample Show")
    show.tmdbID = 9
    show.tvmazeID = 19
    let book = CatalogItem(section: .books, title: "Sample Book")
    book.isbn = "9780000000009"
    let items = [show, movie, book]

    #expect(DuplicateCheck.match(section: .movies, ids: OnlineIDs(tmdb: 9), platform: "", in: items) === movie)
    #expect(DuplicateCheck.match(section: .movies, ids: OnlineIDs(tmdb: 10), platform: "", in: items) == nil)
    // TV goes by TMDB or TVmaze, only among shows.
    #expect(DuplicateCheck.match(section: .tvShows, ids: OnlineIDs(tmdb: 9), platform: "", in: items) === show)
    #expect(DuplicateCheck.match(section: .tvShows, ids: OnlineIDs(tvmaze: 19), platform: "", in: items) === show)
    // Books by ISBN.
    #expect(DuplicateCheck.match(section: .books, ids: OnlineIDs(isbn: "9780000000009"), platform: "", in: items)
        === book)
    #expect(DuplicateCheck.match(section: .books, ids: OnlineIDs(tmdb: 9), platform: "", in: items) == nil)
}

// MARK: - TVmaze

@MainActor @Test func resolverTriesIMDbThenTVDB() async throws {
    let tvmaze = FakeEpisodeProvider()
    tvmaze.setLookup(thetvdb: 800002, to: 100)
    let (tmdb, http) = tmdbTV("tmdb/tv-external-ids.json")

    let id = try await TVmazeResolver().resolve(OnlineIDs(tmdb: 92001), tmdb: tmdb, tvmaze: tvmaze)
    #expect(id == 100)
    #expect(tvmaze.lookupCalls == ["imdb:tt0000002", "tvdb:800002"])
    #expect(await http.urls == [externalIDsURL])

    // A show that already has its TVmaze id needs no lookup.
    let known = FakeEpisodeProvider()
    #expect(try await TVmazeResolver().resolve(OnlineIDs(tmdb: 92001, tvmaze: 55), tmdb: nil, tvmaze: known) == 55)
    #expect(known.lookupCalls.isEmpty)
}

@MainActor @Test func unresolvedShowGetsAnUnmatchedIssueWithItsItemID() async throws {
    let container = try CatalogStore.makeContainer(inMemory: true)
    let context = ModelContext(container)
    let show = CatalogItem(section: .tvShows, title: "Sample Show")
    context.insert(show)
    try context.save()
    let (tmdb, _) = tmdbTV("tmdb/tv-external-ids-empty.json")

    await TVmazeResolver().link(show, ids: OnlineIDs(tmdb: 92001), tmdb: tmdb, tvmaze: FakeEpisodeProvider(),
                                context: context, notifier: RecordingNotifier(), today: tvToday)

    let issues = try context.fetch(FetchDescriptor<CatalogIssue>())
    #expect(issues.map(\.kind) == ["unmatched"])
    #expect(issues.first?.itemID == show.id)
    #expect(issues.first?.title == "Sample Show")
    #expect(issues.first?.detail == "'Sample Show' isn't linked to TVmaze: TVmaze didn't find it.")
    #expect(show.tvmazeID == nil)
}

@MainActor @Test func offlineShowGetsTheCouldntReachIssue() async throws {
    let container = try CatalogStore.makeContainer(inMemory: true)
    let context = ModelContext(container)
    let show = CatalogItem(section: .tvShows, title: "Sample Show")
    context.insert(show)
    try context.save()
    let tvmaze = FakeEpisodeProvider()
    tvmaze.fail(with: .offline)

    await TVmazeResolver().link(show, ids: OnlineIDs(imdb: "tt0000002"), tmdb: nil, tvmaze: tvmaze,
                                context: context, notifier: RecordingNotifier(), today: tvToday)

    let issues = try context.fetch(FetchDescriptor<CatalogIssue>())
    #expect(issues.map(\.kind) == ["unmatched"])
    #expect(issues.first?.itemID == show.id)
    #expect(issues.first?.detail
        == "'Sample Show' isn't linked to TVmaze: couldn't reach TVmaze. Use Link to TVmaze… on its page.")
}

@MainActor @Test func resolvedShowIsLinkedWithItsEpisodes() async throws {
    let container = try CatalogStore.makeContainer(inMemory: true)
    let context = ModelContext(container)
    let show = CatalogItem(section: .tvShows, title: "Sample Show")
    show.status = .watching
    context.insert(show)
    try context.save()
    let tvmaze = FakeEpisodeProvider([ShowDetails(
        id: 100, name: "Sample Show", premiered: ReleaseDay(iso: "2026-06-01"), status: "Running",
        runtime: 30, network: "Example Network", updated: 1,
        episodes: [remoteEp(1, 1, "2026-06-01"), remoteEp(1, 2, "2026-06-08")])])
    tvmaze.setLookup(imdb: "tt0000002", to: 100)
    let (tmdb, _) = tmdbTV("tmdb/tv-external-ids.json")

    await TVmazeResolver().link(show, ids: OnlineIDs(tmdb: 92001), tmdb: tmdb, tvmaze: tvmaze,
                                context: context, notifier: RecordingNotifier(), today: tvToday)

    #expect(show.tvmazeID == 100)
    #expect(show.episodes.count == 2)
    #expect(try context.fetch(FetchDescriptor<CatalogIssue>()).isEmpty)
}

// MARK: - Cover

@MainActor @Test func coverDownloadFailureIsReported() async throws {
    let url = try #require(URL(string: "https://example.com/cover.jpg"))
    let offline = StubHTTPClient(failure: URLError(.notConnectedToInternet))
    await #expect(throws: ProviderError.offline) { try await CoverDownload.data(from: url, http: offline) }
    let missing = StubHTTPClient([url.absoluteString: [.init(status: 404)]])
    await #expect(throws: ProviderError.server(404)) { try await CoverDownload.data(from: url, http: missing) }
    let empty = StubHTTPClient([url.absoluteString: [.init(status: 200)]])
    await #expect(throws: ProviderError.badData) { try await CoverDownload.data(from: url, http: empty) }

    // Saved without its cover, the item gets an issue that says so.
    let container = try CatalogStore.makeContainer(inMemory: true)
    let context = ModelContext(container)
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    var draft = ItemDraft(section: .movies)
    draft.title = "Sample Movie"
    let item = try await draft.insert(into: context, section: .movies, coverStore: CoverStore(directory: dir),
                                      coverDownloadFailed: true)

    #expect(item.coverFileName == nil)
    let issues = try context.fetch(FetchDescriptor<CatalogIssue>())
    #expect(issues.map(\.kind) == ["online"])
    #expect(issues.first?.itemID == item.id)
    #expect(issues.first?.title == "Sample Movie")
    #expect(issues.first?.detail == "Couldn't download the cover of 'Sample Movie'.")
    #expect(try context.fetch(FetchDescriptor<CatalogItem>()).map(\.id) == [item.id])

    // With its cover, no issue.
    let other = try await draft.insert(into: context, section: .movies, coverStore: CoverStore(directory: dir))
    #expect(try context.fetch(FetchDescriptor<CatalogIssue>()).count == 1)
    #expect(other.modelContext != nil)
}

// MARK: - TVmaze: cancellation and TMDB failures

/// A TVmaze whose lookups wait until they are cancelled, then fail as a cancelled request does.
private struct HangingLookupProvider: EpisodeProvider {
    func show(id: Int) async throws(ProviderError) -> ShowDetails { throw .server(404) }
    func searchShows(_ q: String) async throws(ProviderError) -> [SearchResult] { [] }
    func updatedShows(_ window: UpdatesWindow) async throws(ProviderError) -> [Int: Int] { [:] }
    func lookup(imdb: String?, thetvdb: Int?) async throws(ProviderError) -> Int? {
        do {
            try await Task.sleep(for: .seconds(60))
        } catch {
            throw ProviderError.from(error)
        }
        return nil
    }
}

@MainActor @Test func aCancelledLookupFilesNoIssue() async throws {
    let container = try CatalogStore.makeContainer(inMemory: true)
    let context = ModelContext(container)
    let show = CatalogItem(section: .tvShows, title: "Sample Show")
    context.insert(show)
    try context.save()

    let task = Task { @MainActor in
        await TVmazeResolver().link(show, ids: OnlineIDs(imdb: "tt0000002"), tmdb: nil,
                                    tvmaze: HangingLookupProvider(), context: context,
                                    notifier: RecordingNotifier(), today: tvToday)
    }
    try await Task.sleep(for: .milliseconds(100))
    task.cancel()
    await task.value

    #expect(try context.fetch(FetchDescriptor<CatalogIssue>()).isEmpty)
}

@MainActor @Test func aTMDBFailureStillTriesTheKnownIMDbID() async throws {
    let container = try CatalogStore.makeContainer(inMemory: true)
    let context = ModelContext(container)
    let show = CatalogItem(section: .tvShows, title: "Sample Show")
    context.insert(show)
    try context.save()
    let tvmaze = FakeEpisodeProvider([ShowDetails(
        id: 100, name: "Sample Show", premiered: nil, status: "Running", runtime: nil, network: nil,
        updated: 1, episodes: [remoteEp(1, 1, "2026-06-01")])])
    tvmaze.setLookup(imdb: "tt0000002", to: 100)
    let tmdb = TMDBProvider(kind: .tv, token: "test-token",
                            http: StubHTTPClient(failure: URLError(.notConnectedToInternet)))

    await TVmazeResolver().link(show, ids: OnlineIDs(tmdb: 92001, imdb: "tt0000002"), tmdb: tmdb,
                                tvmaze: tvmaze, context: context, notifier: RecordingNotifier(), today: tvToday)
    #expect(show.tvmazeID == 100)
    #expect(try context.fetch(FetchDescriptor<CatalogIssue>()).isEmpty)

    // Without one, the issue blames TMDB, not TVmaze.
    let other = CatalogItem(section: .tvShows, title: "Other Show")
    context.insert(other)
    try context.save()
    await TVmazeResolver().link(other, ids: OnlineIDs(tmdb: 92001), tmdb: tmdb, tvmaze: FakeEpisodeProvider(),
                                context: context, notifier: RecordingNotifier(), today: tvToday)
    let issues = try context.fetch(FetchDescriptor<CatalogIssue>())
    #expect(issues.map(\.itemID) == [other.id])
    #expect(issues.first?.detail
        == "'Other Show' isn't linked to TVmaze: couldn't reach TMDB. Use Link to TVmaze… on its page.")
}

@MainActor @Test func aLinkMadeByHandDuringTheLookupStays() async throws {
    let container = try CatalogStore.makeContainer(inMemory: true)
    let context = ModelContext(container)
    let show = CatalogItem(section: .tvShows, title: "Sample Show")
    context.insert(show)
    try context.save()
    let tvmaze = FakeEpisodeProvider()
    tvmaze.setLookup(imdb: "tt0000002", to: 100)
    // Linked by hand to another show before the lookup answers.
    show.tvmazeID = 200

    await TVmazeResolver().link(show, ids: OnlineIDs(imdb: "tt0000002"), tmdb: nil, tvmaze: tvmaze,
                                context: context, notifier: RecordingNotifier(), today: tvToday)

    #expect(show.tvmazeID == 200)
    #expect(tvmaze.fetchedIDs.isEmpty)
    #expect(try context.fetch(FetchDescriptor<CatalogIssue>()).isEmpty)
}

@MainActor @Test func aLinkThatCannotBeSavedIsReported() async throws {
    struct SaveFailed: Error {}
    let container = try CatalogStore.makeContainer(inMemory: true)
    let context = ModelContext(container)
    let show = CatalogItem(section: .tvShows, title: "Sample Show")
    context.insert(show)
    try context.save()
    let tvmaze = FakeEpisodeProvider([ShowDetails(
        id: 100, name: "Sample Show", premiered: nil, status: "Running", runtime: nil, network: nil,
        updated: 1, episodes: [remoteEp(1, 1, "2026-06-01")])])
    tvmaze.setLookup(imdb: "tt0000002", to: 100)

    await TVmazeResolver().link(show, ids: OnlineIDs(imdb: "tt0000002"), tmdb: nil, tvmaze: tvmaze,
                                context: context, notifier: RecordingNotifier(), today: tvToday,
                                syncSave: { _ in throw SaveFailed() })

    #expect(show.tvmazeID == nil)
    let issues = try context.fetch(FetchDescriptor<CatalogIssue>()).filter { $0.kind == "unmatched" }
    #expect(issues.map(\.itemID) == [show.id])
    #expect(issues.first?.detail
        == "'Sample Show' isn't linked to TVmaze: couldn't save the link. Use Link to TVmaze… on its page.")
}
