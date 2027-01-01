import Foundation

/// A source that can find a book by its ISBN.
protocol ISBNLookup: Sendable {
    func lookup(isbn: String) async throws(ProviderError) -> [SearchResult]
}

/// Asks the primary source, and the fallback when the primary finds nothing or fails.
struct BookSearchProvider: MetadataProvider, ISBNLookup {
    typealias Source = MetadataProvider & ISBNLookup

    private let primary: any Source
    private let fallback: any Source

    init(primary: any Source, fallback: any Source) {
        self.primary = primary
        self.fallback = fallback
    }

    func search(_ query: String) async throws(ProviderError) -> [SearchResult] {
        try await ask { (source: any Source) async throws(ProviderError) -> [SearchResult] in
            try await source.search(query)
        }
    }

    func lookup(isbn: String) async throws(ProviderError) -> [SearchResult] {
        try await ask { (source: any Source) async throws(ProviderError) -> [SearchResult] in
            try await source.lookup(isbn: isbn)
        }
    }

    private func ask(
        _ request: (any Source) async throws(ProviderError) -> [SearchResult]
    ) async throws(ProviderError) -> [SearchResult] {
        do throws(ProviderError) {
            let results = try await request(primary)
            if !results.isEmpty { return results }
        } catch {
            // Without a network the fallback would fail too.
            if error == .offline { throw error }
        }
        return try await request(fallback)
    }
}
