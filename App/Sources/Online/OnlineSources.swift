import Foundation
import Observation

/// Builds the online source for each need, with the keys the user has saved.
/// A missing key is reported before any request is made.
@MainActor
struct OnlineSources {
    private let keys: APIKeyStore
    private let http: any HTTPClient

    init(keys: APIKeyStore, http: any HTTPClient) {
        self.keys = keys
        self.http = http
    }

    func searchProvider(for section: CatalogSection) throws(ProviderError) -> any MetadataProvider {
        switch section {
        case .movies: try tmdb(.movie)
        case .tvShows: try tmdb(.tv)
        case .videogames: try igdb()
        case .books, .comics, .mangas: bookSearch
        }
    }

    func isbnLookup() -> any ISBNLookup {
        bookSearch
    }

    var tvmaze: TVmazeProvider {
        TVmazeProvider(http: http)
    }

    func tmdb(_ kind: TMDBKind) throws(ProviderError) -> TMDBProvider {
        TMDBProvider(kind: kind, token: try value(.tmdbReadAccessToken), http: http)
    }

    func igdb() throws(ProviderError) -> IGDBProvider {
        IGDBProvider(clientID: try value(.igdbClientID), clientSecret: try value(.igdbClientSecret), http: http)
    }

    private var bookSearch: BookSearchProvider {
        BookSearchProvider(primary: OpenLibraryProvider(http: http), fallback: GoogleBooksProvider(http: http))
    }

    private func value(_ key: APIKey) throws(ProviderError) -> String {
        guard let value = keys.value(for: key) else { throw .missingKey }
        return value
    }
}

/// The app's way online, passed to the views through the environment.
@MainActor @Observable
final class OnlineServices {
    let sources: OnlineSources
    let http: any HTTPClient

    init(keys: APIKeyStore, http: any HTTPClient) {
        self.sources = OnlineSources(keys: keys, http: http)
        self.http = http
    }
}

/// Stands in for the network in UI tests, which must never go online.
struct OfflineHTTPClient: HTTPClient {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        throw URLError(.notConnectedToInternet)
    }
}
