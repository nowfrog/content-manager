import Foundation
import Testing
@testable import ContentManager

private let base = "https://api.tvmaze.com"
private let searchURL = "\(base)/search/shows?q=Sample%20Show"

private actor SleepLog {
    private(set) var durations: [Duration] = []
    func add(_ duration: Duration) { durations.append(duration) }
}

private func provider(_ http: StubHTTPClient, log: SleepLog = SleepLog()) -> TVmazeProvider {
    TVmazeProvider(http: http, sleep: { await log.add($0) })
}

private func day(_ iso: String) throws -> ReleaseDay {
    try #require(ReleaseDay(iso: iso))
}

@Test func searchParsesShows() async throws {
    let http = StubHTTPClient([searchURL: [.init(fixture: "tvmaze/search-shows.json")]])
    let results = try await provider(http).search("Sample Show")

    let first = try #require(results.first)
    let premiered = try day("2025-03-04")
    #expect(first.title == "Sample Show")
    #expect(first.year == .year(2025))
    #expect(first.releaseDay == premiered)
    #expect(first.coverURL == URL(string: "https://static.example.com/medium/sample-show.jpg"))
    #expect(first.ids.tvmaze == 90001)
    #expect(first.ids.imdb == "tt0000001")
    #expect(first.catalogKey == "tvmaze:90001")
    #expect(results.count == 2)
    #expect(results.last?.year == ItemYear.none)
    #expect(results.last?.coverURL == nil)
    #expect(await http.urls == [searchURL])
}

@Test func showDetailsParseEpisodesAndInfo() async throws {
    let http = StubHTTPClient([
        "\(base)/shows/90001?embed=episodes": [.init(fixture: "tvmaze/show-embed-episodes.json")],
    ])
    let show = try await provider(http).show(id: 90001)
    let premiered = try day("2025-03-04")

    #expect(show.id == 90001)
    #expect(show.name == "Sample Show")
    #expect(show.premiered == premiered)
    #expect(show.status == "Running")
    #expect(show.runtime == 50)
    #expect(show.network == "Example Network")
    #expect(show.updated == 1_798_700_000)
    #expect(show.episodes.count == 3)
    #expect(show.episodes.first == RemoteEpisode(
        id: 700001, season: 1, number: 1, name: "First Example", airDay: premiered))
    #expect(show.episodes[1].number == nil)
    #expect(show.episodes[2].airDay == nil)
}

@Test func webChannelStandsInForNetwork() async throws {
    let http = StubHTTPClient([
        "\(base)/shows/90002?embed=episodes": [.init(fixture: "tvmaze/show-web-channel.json")],
    ])
    let show = try await provider(http).show(id: 90002)

    #expect(show.network == "Example Stream")
    #expect(show.runtime == 32)
    #expect(show.episodes.isEmpty)
}

@Test func updatesParse() async throws {
    let http = StubHTTPClient([
        "\(base)/updates/shows?since=day": [.init(fixture: "tvmaze/updates-day.json")],
    ])
    let updates = try await provider(http).updatedShows(.day)

    #expect(updates == [90001: 1_798_700_000, 90002: 1_798_700_002])
}

@Test func lookupFindsTheShow() async throws {
    let http = StubHTTPClient(["\(base)/lookup/shows?imdb=tt0000001": [.init(fixture: "tvmaze/lookup.json")]])

    #expect(try await provider(http).lookup(imdb: "tt0000001", thetvdb: 800001) == 90001)
}

@Test func lookupReturnsNilOn404() async throws {
    let byIMDb = "\(base)/lookup/shows?imdb=tt0000009"
    let byTVDB = "\(base)/lookup/shows?thetvdb=800009"
    let http = StubHTTPClient([byIMDb: [.init(status: 404)], byTVDB: [.init(status: 404)]])

    #expect(try await provider(http).lookup(imdb: "tt0000009", thetvdb: 800009) == nil)
    #expect(await http.urls == [byIMDb, byTVDB])
}

@Test func rateLimitedRetriesOnceAfterRetryAfter() async throws {
    let http = StubHTTPClient([searchURL: [
        .init(status: 429, headers: ["Retry-After": "3"]),
        .init(fixture: "tvmaze/search-shows.json"),
    ]])
    let log = SleepLog()
    let results = try await provider(http, log: log).searchShows("Sample Show")

    #expect(results.first?.title == "Sample Show")
    #expect(await log.durations == [.seconds(3)])
    #expect(await http.urls == [searchURL, searchURL])
}

@Test func retryAfterWaitsAtMostTenSeconds() async throws {
    let http = StubHTTPClient([searchURL: [
        .init(status: 429, headers: ["Retry-After": "120"]),
        .init(fixture: "tvmaze/search-shows.json"),
    ]])
    let log = SleepLog()
    _ = try await provider(http, log: log).searchShows("Sample Show")

    #expect(await log.durations == [.seconds(10)])
}

@Test func offlineIsReported() async {
    let http = StubHTTPClient(failure: URLError(.notConnectedToInternet))

    await #expect(throws: ProviderError.offline) {
        try await provider(http).search("Sample Show")
    }
}
