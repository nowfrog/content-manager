import Foundation
import Testing
@testable import ContentManager

private let base = "https://api.themoviedb.org/3"
private let movieSearchURL = "\(base)/search/movie?query=Example%20Movie&include_adult=false"

private func day(_ iso: String) throws -> ReleaseDay {
    try #require(ReleaseDay(iso: iso))
}

/// Every TMDB request is a GET with the token in the header and no body.
private func expectBearerGET(_ http: StubHTTPClient, _ urls: [String]) async {
    #expect(await http.urls == urls)
    for request in await http.requests {
        #expect(request.httpMethod == "GET")
        #expect(request.allHTTPHeaderFields == ["Authorization": "Bearer test-token"])
        #expect(request.httpBody == nil)
    }
}

@Test func tmdbSearchMovieParsesAndSendsBearer() async throws {
    let http = StubHTTPClient([movieSearchURL: [.init(fixture: "tmdb/search-movie.json")]])
    let results = try await TMDBProvider(kind: .movie, token: "test-token", http: http).search("Example Movie")

    let first = try #require(results.first)
    let release = try day("2027-12-18")
    #expect(results.count == 3)
    #expect(first.id == "tmdb:91001")
    #expect(first.title == "Example Movie")
    #expect(first.year == .year(2027))
    #expect(first.releaseDay == release)
    #expect(first.coverURL == URL(string: "https://image.tmdb.org/t/p/w342/example-movie.jpg"))
    #expect(first.platforms.isEmpty)
    #expect(first.ids == OnlineIDs(tmdb: 91001))
    #expect(first.catalogKey == "tmdb:91001")
    await expectBearerGET(http, [movieSearchURL])
}

@Test func tmdbSearchTVReadsNameAndFirstAirDate() async throws {
    let url = "\(base)/search/tv?query=Sample%20%26%20Show&include_adult=false"
    let http = StubHTTPClient([url: [.init(fixture: "tmdb/search-tv.json")]])
    let results = try await TMDBProvider(kind: .tv, token: "test-token", http: http).search("Sample & Show")

    let first = try #require(results.first)
    let premiered = try day("2025-03-04")
    #expect(first.title == "Sample Show")
    #expect(first.year == .year(2025))
    #expect(first.releaseDay == premiered)
    #expect(first.coverURL == URL(string: "https://image.tmdb.org/t/p/w342/sample-show.jpg"))
    await expectBearerGET(http, [url])
}

@Test func tmdbEmptyDateIsTBA() async throws {
    let http = StubHTTPClient([movieSearchURL: [.init(fixture: "tmdb/search-movie.json")]])
    let results = try await TMDBProvider(kind: .movie, token: "test-token", http: http).search("Example Movie")

    try #require(results.count == 3)
    for result in results.dropFirst() {
        #expect(result.year == .tba)
        #expect(result.releaseDay == nil)
        #expect(result.coverURL == nil)
    }
}

@Test func tmdb401IsUnauthorized() async {
    let http = StubHTTPClient([movieSearchURL: [.init(status: 401)]])

    await #expect(throws: ProviderError.unauthorized) {
        try await TMDBProvider(kind: .movie, token: "test-token", http: http).search("Example Movie")
    }
}

@Test func tmdbReleaseInfoAsksForTheMovieOrTheShow() async throws {
    let movieURL = "\(base)/movie/91001"
    let tvURL = "\(base)/tv/92001"
    let http = StubHTTPClient([
        movieURL: [.init(fixture: "tmdb/movie.json")],
        tvURL: [.init(fixture: "tmdb/tv.json")],
    ])
    let movie = try await TMDBProvider(kind: .movie, token: "test-token", http: http).releaseInfo(id: 91001)
    let show = try await TMDBProvider(kind: .tv, token: "test-token", http: http).releaseInfo(id: 92001)
    let release = try day("2027-12-18")
    let premiered = try day("2025-03-04")

    #expect(movie == ReleaseInfo(year: .year(2027), day: release))
    #expect(show == ReleaseInfo(year: .year(2025), day: premiered))
    await expectBearerGET(http, [movieURL, tvURL])
}

@Test func tmdbExternalIDsParse() async throws {
    let url = "\(base)/tv/92001/external_ids"
    let http = StubHTTPClient([url: [.init(fixture: "tmdb/tv-external-ids.json")]])
    let ids = try await TMDBProvider(kind: .tv, token: "test-token", http: http).externalIDs(tvID: 92001)

    #expect(ids.imdb == "tt0000002")
    #expect(ids.tvdb == 800002)
    await expectBearerGET(http, [url])
}

@Test func tmdbEmptyIMDbIDIsNil() async throws {
    let url = "\(base)/tv/92001/external_ids"
    let http = StubHTTPClient([url: [.init(fixture: "tmdb/tv-external-ids-empty.json")]])
    let ids = try await TMDBProvider(kind: .tv, token: "test-token", http: http).externalIDs(tvID: 92001)

    #expect(ids.imdb == nil)
    #expect(ids.tvdb == nil)
}
