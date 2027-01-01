import Foundation
import os
import Testing
@testable import ContentManager

private let tokenURL = "https://id.twitch.tv/oauth2/token"
    + "?client_id=test-client-id&client_secret=test-client-secret&grant_type=client_credentials"
private let gamesURL = "https://api.igdb.com/v4/games"
private let start = Date(timeIntervalSince1970: 1_798_761_600)

private func searchBody(_ q: String) -> String {
    "search \"\(q)\"; fields name,first_release_date,cover.image_id,platforms.name,"
        + "game_localizations.name,game_localizations.region.identifier,"
        + "game_localizations.region.name; limit 20;"
}

private func stub(games: [StubHTTPClient.Response] = [.init(fixture: "igdb/games-search.json")]) -> StubHTTPClient {
    StubHTTPClient([tokenURL: [.init(fixture: "igdb/token.json")], gamesURL: games])
}

private func provider(
    _ http: StubHTTPClient,
    tokens: TwitchTokenCache = TwitchTokenCache(),
    now: @escaping @Sendable () -> Date = { start }
) -> IGDBProvider {
    IGDBProvider(
        clientID: "test-client-id", clientSecret: "test-client-secret", http: http, tokens: tokens, now: now)
}

private func bodies(_ http: StubHTTPClient) async -> [String?] {
    await http.requests.map { $0.httpBody.map { String(decoding: $0, as: UTF8.self) } }
}

@Test func igdbFetchesATokenOnceAndReusesIt() async throws {
    let http = stub()
    let igdb = provider(http)
    _ = try await igdb.search("Example Game")
    _ = try await igdb.search("Example Game")

    #expect(await http.urls == [tokenURL, gamesURL, gamesURL])
    let requests = await http.requests
    try #require(requests.count == 3)
    #expect(requests[0].httpMethod == "POST")
    #expect(requests[0].httpBody == nil)
    #expect(requests[1].httpMethod == "POST")
    #expect(requests[1].allHTTPHeaderFields == [
        "Client-ID": "test-client-id", "Authorization": "Bearer test-access-token",
    ])
    #expect(await bodies(http) == [nil, searchBody("Example Game"), searchBody("Example Game")])
}

@Test func igdbRefreshesAnExpiredToken() async throws {
    let http = stub()
    let clock = OSAllocatedUnfairLock(initialState: start)
    let igdb = provider(http, now: { clock.withLock { $0 } })
    _ = try await igdb.search("Example Game")

    // The token lasts 5000 seconds and is dropped 60 seconds early.
    clock.withLock { $0 = start.addingTimeInterval(4939) }
    _ = try await igdb.search("Example Game")
    #expect(await http.urls == [tokenURL, gamesURL, gamesURL])

    clock.withLock { $0 = start.addingTimeInterval(4940) }
    _ = try await igdb.search("Example Game")
    #expect(await http.urls == [tokenURL, gamesURL, gamesURL, tokenURL, gamesURL])
}

@Test func igdbRefreshesTheTokenOnceOn401() async throws {
    let http = stub(games: [.init(status: 401), .init(fixture: "igdb/games-search.json")])
    let results = try await provider(http).search("Example Game")

    #expect(results.count == 2)
    #expect(await http.urls == [tokenURL, gamesURL, tokenURL, gamesURL])
}

@Test func igdbSecond401IsUnauthorized() async {
    let http = stub(games: [.init(status: 401)])

    await #expect(throws: ProviderError.unauthorized) {
        try await provider(http).search("Example Game")
    }
    #expect(await http.urls == [tokenURL, gamesURL, tokenURL, gamesURL])
}

@Test(arguments: [400, 403])
func igdbRefusedCredentialsAreUnauthorized(status: Int) async {
    let http = StubHTTPClient([tokenURL: [.init(status: status)]])

    await #expect(throws: ProviderError.unauthorized) {
        try await provider(http).search("Example Game")
    }
    #expect(await http.urls == [tokenURL])
}

@Test func igdbDoesNotReuseATokenForOtherCredentials() async throws {
    let otherURL = "https://id.twitch.tv/oauth2/token"
        + "?client_id=test-client-id&client_secret=test-other-secret&grant_type=client_credentials"
    let http = StubHTTPClient([
        tokenURL: [.init(fixture: "igdb/token.json")],
        otherURL: [.init(fixture: "igdb/token.json")],
        gamesURL: [.init(fixture: "igdb/games-search.json")],
    ])
    let tokens = TwitchTokenCache()
    _ = try await provider(http, tokens: tokens).search("Example Game")
    let other = IGDBProvider(
        clientID: "test-client-id", clientSecret: "test-other-secret", http: http, tokens: tokens, now: { start })
    _ = try await other.search("Example Game")

    #expect(await http.urls == [tokenURL, gamesURL, otherURL, gamesURL])
}

@Test func igdbSearchEscapesQuotes() async throws {
    let http = stub()
    _ = try await provider(http).search(#"The "Best" \ Game"#)

    #expect(await bodies(http).last == searchBody(#"The \"Best\" \\ Game"#))
}

@Test func igdbParsesPlatformsAndRegionalTitles() async throws {
    let results = try await provider(stub()).search("Example Game")

    try #require(results.count == 2)
    let first = results[0]
    // 23:30 UTC: the day is read in UTC, whatever the device's time zone.
    let release = try #require(ReleaseDay(iso: "2027-12-18"))
    #expect(first.id == "igdb:93001")
    #expect(first.title == "Example Game")
    #expect(first.year == .year(2027))
    #expect(first.releaseDay == release)
    #expect(first.coverURL == URL(string: "https://images.igdb.com/igdb/image/upload/t_cover_big/co0000x.jpg"))
    #expect(first.platforms == ["Nintendo Switch", "PlayStation 5"])
    #expect(first.ids == OnlineIDs(igdb: 93001))
    // IGDB has no North American region: the NTSC-U title is the game's own name. Korea is ignored.
    #expect(first.regionalTitles == [.pal: "Example Game Europe", .japan: "Example Gemu"])
    #expect(results[1].year == .tba)
    #expect(results[1].releaseDay == nil)
    #expect(results[1].coverURL == nil)
    #expect(results[1].platforms.isEmpty)
    #expect(results[1].regionalTitles.isEmpty)
}

@Test func igdbReleaseInfoAsksForOneGame() async throws {
    let http = stub(games: [.init(fixture: "igdb/game-release.json")])
    let info = try await provider(http).releaseInfo(gameID: 93001)
    let release = try #require(ReleaseDay(iso: "2027-12-18"))

    #expect(info == ReleaseInfo(year: .year(2027), day: release))
    #expect(await http.urls == [tokenURL, gamesURL])
    #expect(await http.requests.last?.httpMethod == "POST")
    #expect(await bodies(http).last == "fields first_release_date; where id = 93001;")
}

@Test(arguments: ["igdb/games-search-snake-case-regions.json", "igdb/games-search-region-names.json"])
func igdbReadsOtherRegionForms(fixture: String) async throws {
    let results = try await provider(stub(games: [.init(fixture: fixture)])).search("Example Game")

    #expect(results.first?.regionalTitles == [
        .pal: "Example Game Europe", .ntsc: "Example Game America", .japan: "Example Gemu",
    ])
}

@Test func igdbUnknownGameIsNotFound() async {
    let http = stub(games: [.init(fixture: "igdb/empty.json")])

    await #expect(throws: ProviderError.server(404)) {
        try await provider(http).releaseInfo(gameID: 93009)
    }
}
