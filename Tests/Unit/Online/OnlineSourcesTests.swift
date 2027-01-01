import Foundation
import Testing
@testable import ContentManager

@MainActor
private func sources(_ values: [APIKey: String], http: any HTTPClient) throws -> OnlineSources {
    let keys = APIKeyStore(store: InMemorySecretStore())
    for (key, value) in values {
        try keys.set(value, for: key)
    }
    return OnlineSources(keys: keys, http: http)
}

private let allKeys: [APIKey: String] = [
    .tmdbReadAccessToken: "test-token",
    .igdbClientID: "test-client-id",
    .igdbClientSecret: "test-client-secret",
]

@MainActor @Test func missingTMDBTokenThrowsMissingKeyWithoutARequest() async throws {
    let http = StubHTTPClient()
    let sources = try sources([:], http: http)

    #expect(throws: ProviderError.missingKey) { try sources.searchProvider(for: .movies) }
    #expect(throws: ProviderError.missingKey) { try sources.searchProvider(for: .tvShows) }
    #expect(throws: ProviderError.missingKey) { try sources.tmdb(.movie) }
    #expect(await http.requests.isEmpty)
}

@MainActor @Test func missingIGDBSecretThrowsMissingKey() async throws {
    let http = StubHTTPClient()
    let sources = try sources([.igdbClientID: "test-client-id"], http: http)

    #expect(throws: ProviderError.missingKey) { try sources.searchProvider(for: .videogames) }
    #expect(throws: ProviderError.missingKey) { try sources.igdb() }
    #expect(await http.requests.isEmpty)
}

@MainActor @Test func eachSectionHasItsSource() throws {
    let sources = try sources(allKeys, http: StubHTTPClient())

    #expect((try sources.searchProvider(for: .movies) as? TMDBProvider)?.kind == .movie)
    #expect((try sources.searchProvider(for: .tvShows) as? TMDBProvider)?.kind == .tv)
    #expect(try sources.searchProvider(for: .videogames) is IGDBProvider)
    for section in [CatalogSection.books, .comics, .mangas] {
        #expect(try sources.searchProvider(for: section) is BookSearchProvider)
    }
    #expect(sources.isbnLookup() is BookSearchProvider)
}

@MainActor @Test func booksNeedNoKey() throws {
    let sources = try sources([:], http: StubHTTPClient())

    #expect(try sources.searchProvider(for: .books) is BookSearchProvider)
}

@Test func offlineClientNeverGoesOnline() async {
    await #expect(throws: ProviderError.offline) {
        try await TVmazeProvider(http: OfflineHTTPClient()).search("Sample Show")
    }
}
