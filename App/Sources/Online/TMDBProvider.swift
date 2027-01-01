import Foundation

/// The release of an entry as an online catalog tells it now.
struct ReleaseInfo: Equatable, Sendable {
    var year: ItemYear
    var day: ReleaseDay?

    /// A catalog entry with no date has not been announced yet.
    init(day: ReleaseDay?) {
        self.init(year: day.map { .year($0.year) } ?? .tba, day: day)
    }

    init(year: ItemYear, day: ReleaseDay?) {
        self.year = year
        self.day = day
    }
}

enum TMDBKind: Sendable {
    case movie, tv

    var path: String {
        switch self {
        case .movie: "movie"
        case .tv: "tv"
        }
    }
}

/// TMDB (https://developer.themoviedb.org), with the user's own Read Access Token.
struct TMDBProvider: MetadataProvider {
    private static let baseURL = "https://api.themoviedb.org/3"

    let kind: TMDBKind
    private let token: String
    private let http: any HTTPClient

    init(kind: TMDBKind, token: String, http: any HTTPClient) {
        self.kind = kind
        self.token = token
        self.http = http
    }

    func search(_ query: String) async throws(ProviderError) -> [SearchResult] {
        let page: Page = try await get("/search/\(kind.path)?query=\(query.queryEncoded)&include_adult=false")
        return page.results.compactMap(\.searchResult)
    }

    /// `id` is a movie or a show, following `kind`.
    func releaseInfo(id: Int) async throws(ProviderError) -> ReleaseInfo {
        let entry: Entry = try await get("/\(kind.path)/\(id)")
        return ReleaseInfo(day: entry.day)
    }

    func externalIDs(tvID: Int) async throws(ProviderError) -> (imdb: String?, tvdb: Int?) {
        let ids: ExternalIDs = try await get("/tv/\(tvID)/external_ids")
        return (ids.imdb_id.flatMap { $0.isEmpty ? nil : $0 }, ids.tvdb_id)
    }

    private func get<Response: Decodable>(_ path: String) async throws(ProviderError) -> Response {
        var request = try URLRequest.to(Self.baseURL + path)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return try await http.json(for: request)
    }
}

// MARK: - TMDB JSON

private struct Page: Decodable {
    let results: [Entry]
}

/// A movie (`title`, `release_date`) or a show (`name`, `first_air_date`).
private struct Entry: Decodable {
    let id: Int
    let title: String?
    let name: String?
    let release_date: String?
    let first_air_date: String?
    let poster_path: String?

    /// TMDB sends an empty string for a date it does not have.
    var day: ReleaseDay? {
        (release_date ?? first_air_date).flatMap { ReleaseDay(iso: $0) }
    }

    /// Nil for an entry without a title, which could not be shown.
    var searchResult: SearchResult? {
        guard let title = title ?? name, !title.isEmpty else { return nil }
        let release = ReleaseInfo(day: day)
        return SearchResult(
            id: "tmdb:\(id)",
            title: title,
            year: release.year,
            releaseDay: release.day,
            coverURL: poster_path.flatMap { URL(string: "https://image.tmdb.org/t/p/w342\($0)") },
            platforms: [],
            ids: OnlineIDs(tmdb: id),
            regionalTitles: [:]
        )
    }
}

private struct ExternalIDs: Decodable {
    let imdb_id: String?
    let tvdb_id: Int?
}
