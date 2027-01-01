import Foundation

/// Open Library (https://openlibrary.org/developers/api). It needs no key.
struct OpenLibraryProvider: MetadataProvider, ISBNLookup {
    private static let searchURL = "https://openlibrary.org/search.json"
    private static let fields = "fields=key,title,first_publish_year,cover_i,isbn&limit=20"

    private let http: any HTTPClient

    init(http: any HTTPClient) {
        self.http = http
    }

    func search(_ query: String) async throws(ProviderError) -> [SearchResult] {
        let docs = try await docs("q=\(query.queryEncoded)")
        // A work lists the ISBNs of all its editions: any 13-digit one identifies it.
        return docs.map { doc in doc.searchResult(isbn: doc.isbn?.first { $0.count == 13 }) }
    }

    func lookup(isbn: String) async throws(ProviderError) -> [SearchResult] {
        let docs = try await docs("isbn=\(isbn.queryEncoded)")
        return docs.map { $0.searchResult(isbn: isbn) }
    }

    private func docs(_ query: String) async throws(ProviderError) -> [Doc] {
        let request = try URLRequest.to("\(Self.searchURL)?\(query)&\(Self.fields)")
        let page: Page = try await http.json(for: request)
        return page.docs
    }
}

// MARK: - Open Library JSON

private struct Page: Decodable {
    let docs: [Doc]
}

private struct Doc: Decodable {
    let key: String
    let title: String
    let first_publish_year: Int?
    let cover_i: Int?
    let isbn: [String]?

    func searchResult(isbn: String?) -> SearchResult {
        SearchResult(
            id: "openlibrary:\(key)",
            title: title,
            year: first_publish_year.map { .year($0) } ?? .none,
            releaseDay: nil,
            coverURL: cover_i.flatMap { URL(string: "https://covers.openlibrary.org/b/id/\($0)-M.jpg") },
            platforms: [],
            ids: OnlineIDs(isbn: isbn),
            regionalTitles: [:]
        )
    }
}
