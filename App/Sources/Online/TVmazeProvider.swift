import Foundation

struct RemoteEpisode: Equatable, Sendable {
    let id: Int
    let season: Int
    /// Nil for a special.
    let number: Int?
    let name: String
    let airDay: ReleaseDay?
}

struct ShowDetails: Equatable, Sendable {
    let id: Int
    let name: String
    let premiered: ReleaseDay?
    let status: String?
    let runtime: Int?
    let network: String?
    let updated: Int?
    let episodes: [RemoteEpisode]
}

/// How far back to ask for changed shows.
enum UpdatesWindow: String {
    case day, week, month
}

/// A source of TV shows and their episodes.
protocol EpisodeProvider: Sendable {
    func show(id: Int) async throws(ProviderError) -> ShowDetails
    func searchShows(_ q: String) async throws(ProviderError) -> [SearchResult]
    /// When each changed show was last updated, by show id.
    func updatedShows(_ window: UpdatesWindow) async throws(ProviderError) -> [Int: Int]
    func lookup(imdb: String?, thetvdb: Int?) async throws(ProviderError) -> Int?
}

/// TVmaze (https://www.tvmaze.com/api). It needs no key.
struct TVmazeProvider: MetadataProvider, EpisodeProvider {
    private static let baseURL = "https://api.tvmaze.com"

    private let http: any HTTPClient
    private let sleep: @Sendable (Duration) async throws -> Void

    init(
        http: any HTTPClient,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.http = http
        self.sleep = sleep
    }

    func search(_ query: String) async throws(ProviderError) -> [SearchResult] {
        try await searchShows(query)
    }

    func searchShows(_ q: String) async throws(ProviderError) -> [SearchResult] {
        let hits: [SearchHit] = try await get("/search/shows?q=\(Self.encoded(q))")
        return hits.map(\.show.searchResult)
    }

    func show(id: Int) async throws(ProviderError) -> ShowDetails {
        let show: EpisodeShow = try await get("/shows/\(id)?embed=episodes")
        return show.details
    }

    func updatedShows(_ window: UpdatesWindow) async throws(ProviderError) -> [Int: Int] {
        let updates: [String: Int] = try await get("/updates/shows?since=\(window.rawValue)")
        return Dictionary(uniqueKeysWithValues: updates.compactMap { key, updated in
            Int(key).map { ($0, updated) }
        })
    }

    func lookup(imdb: String?, thetvdb: Int?) async throws(ProviderError) -> Int? {
        var paths: [String] = []
        if let imdb { paths.append("/lookup/shows?imdb=\(Self.encoded(imdb))") }
        if let thetvdb { paths.append("/lookup/shows?thetvdb=\(thetvdb)") }
        for path in paths {
            do throws(ProviderError) {
                let show: ShowID = try await get(path)
                return show.id
            } catch .server(404) {
                continue
            }
        }
        return nil
    }

    private static func encoded(_ value: String) -> String {
        // Stricter than `.urlQueryAllowed`, which leaves "&" and "+" to be read as syntax.
        let allowed = CharacterSet(
            charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    private func get<Response: Decodable>(_ path: String) async throws(ProviderError) -> Response {
        guard let url = URL(string: Self.baseURL + path) else { throw .badData }
        var (data, response) = try await send(URLRequest(url: url))
        if response.statusCode == 429 {
            let seconds = response.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init) ?? 2
            do {
                try await sleep(.seconds(seconds))
            } catch {
                throw ProviderError.from(error)
            }
            (data, response) = try await send(URLRequest(url: url))
        }
        switch response.statusCode {
        case 200..<300: break
        case 401, 403: throw .unauthorized
        case 429: throw .rateLimited
        default: throw .server(response.statusCode)
        }
        do {
            return try JSONDecoder().decode(Response.self, from: data)
        } catch {
            throw .badData
        }
    }

    private func send(_ request: URLRequest) async throws(ProviderError) -> (Data, HTTPURLResponse) {
        do {
            return try await http.send(request)
        } catch {
            throw ProviderError.from(error)
        }
    }
}

// MARK: - TVmaze JSON

private struct SearchHit: Decodable {
    let show: Show
}

private struct ShowID: Decodable {
    let id: Int
}

private struct Show: Decodable {
    struct Channel: Decodable {
        let name: String
    }

    struct Image: Decodable {
        let medium: String?
    }

    struct Externals: Decodable {
        let imdb: String?
    }

    let id: Int
    let name: String
    let premiered: String?
    let status: String?
    let runtime: Int?
    let averageRuntime: Int?
    let network: Channel?
    let webChannel: Channel?
    let updated: Int?
    let image: Image?
    let externals: Externals?

    var premieredDay: ReleaseDay? {
        premiered.flatMap { ReleaseDay(iso: $0) }
    }

    var searchResult: SearchResult {
        let day = premieredDay
        return SearchResult(
            id: "tvmaze:\(id)",
            title: name,
            year: day.map { .year($0.year) } ?? .none,
            releaseDay: day,
            coverURL: image?.medium.flatMap { URL(string: $0) },
            platforms: [],
            ids: OnlineIDs(imdb: externals?.imdb, tvmaze: id),
            regionalTitles: [:]
        )
    }
}

/// `/shows/{id}?embed=episodes`: the show's own fields plus the embedded list.
/// The list is required, so a reply without it is never read as a show with no episodes.
private struct EpisodeShow: Decodable {
    struct Episode: Decodable {
        let id: Int
        let season: Int
        let number: Int?
        let name: String?
        let airdate: String?
    }

    struct Embedded: Decodable {
        let episodes: [Episode]
    }

    enum CodingKeys: String, CodingKey {
        case embedded = "_embedded"
    }

    let show: Show
    let embedded: Embedded

    init(from decoder: any Decoder) throws {
        show = try Show(from: decoder)
        embedded = try decoder.container(keyedBy: CodingKeys.self).decode(Embedded.self, forKey: .embedded)
    }

    var details: ShowDetails {
        ShowDetails(
            id: show.id,
            name: show.name,
            premiered: show.premieredDay,
            status: show.status,
            runtime: show.runtime ?? show.averageRuntime,
            network: show.network?.name ?? show.webChannel?.name,
            updated: show.updated,
            episodes: embedded.episodes.map {
                RemoteEpisode(
                    id: $0.id, season: $0.season, number: $0.number, name: $0.name ?? "",
                    airDay: $0.airdate.flatMap { ReleaseDay(iso: $0) })
            }
        )
    }
}
