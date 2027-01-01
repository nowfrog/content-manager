import Foundation

/// A source that can find a book by its ISBN.
protocol ISBNLookup: Sendable {
    func lookup(isbn: String) async throws(ProviderError) -> [SearchResult]
}

/// Asks the primary source, and the fallback when the primary finds nothing or fails.
/// A fallback that is only unavailable does not turn "nothing found" into an error.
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
        var primaryFoundNothing = false
        do throws(ProviderError) {
            let results = try await request(primary)
            if !results.isEmpty { return results }
            primaryFoundNothing = true
        } catch {
            // Without a network the fallback would fail too, and a cancelled search is over.
            if error == .offline || Task.isCancelled { throw error }
        }
        do throws(ProviderError) {
            return try await request(fallback)
        } catch {
            if primaryFoundNothing, error.isUnavailable { return [] }
            throw error
        }
    }
}

private extension ProviderError {
    /// The source is over its quota or failing on its side.
    var isUnavailable: Bool {
        switch self {
        case .rateLimited: true
        case .server(let status): (500..<600).contains(status)
        default: false
        }
    }
}
