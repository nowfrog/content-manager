import Foundation

/// Google Books (https://developers.google.com/books), used without a key.
struct GoogleBooksProvider: MetadataProvider, ISBNLookup {
    private static let volumesURL = "https://www.googleapis.com/books/v1/volumes"

    private let http: any HTTPClient

    init(http: any HTTPClient) {
        self.http = http
    }

    func search(_ query: String) async throws(ProviderError) -> [SearchResult] {
        try await volumes(query.queryEncoded).compactMap { $0.searchResult(isbn: $0.isbn13) }
    }

    func lookup(isbn: String) async throws(ProviderError) -> [SearchResult] {
        try await volumes("isbn:\(isbn.queryEncoded)").compactMap { $0.searchResult(isbn: isbn) }
    }

    private func volumes(_ q: String) async throws(ProviderError) -> [Volume] {
        let request = try URLRequest.to("\(Self.volumesURL)?q=\(q)&maxResults=20")
        let page: Page = try await http.json(for: request)
        // With no match the list is left out altogether.
        return page.items ?? []
    }
}

// MARK: - Google Books JSON

private struct Page: Decodable {
    /// Required, so that a reply of another shape is not read as "no match".
    let totalItems: Int
    let items: [Volume]?
}

private struct Volume: Decodable {
    struct Info: Decodable {
        struct Images: Decodable {
            let thumbnail: String?
        }

        struct Identifier: Decodable {
            let type: String
            let identifier: String
        }

        let title: String?
        let publishedDate: String?
        let imageLinks: Images?
        let industryIdentifiers: [Identifier]?
    }

    let id: String
    let volumeInfo: Info

    var isbn13: String? {
        volumeInfo.industryIdentifiers?.first { $0.type == "ISBN_13" }?.identifier
    }

    /// Nil for a volume without a title, which could not be shown.
    func searchResult(isbn: String?) -> SearchResult? {
        guard let title = volumeInfo.title else { return nil }
        // `publishedDate` is "2019", "2019-05" or "2019-05-01".
        let year = volumeInfo.publishedDate.flatMap { Int($0.prefix(4)) }
        // The links come as http, which the app may not load.
        let cover = volumeInfo.imageLinks?.thumbnail.map {
            $0.hasPrefix("http://") ? "https://" + $0.dropFirst("http://".count) : $0
        }
        return SearchResult(
            id: "googlebooks:\(id)",
            title: title,
            year: year.map { .year($0) } ?? .none,
            releaseDay: nil,
            coverURL: cover.flatMap { URL(string: $0) },
            platforms: [],
            ids: OnlineIDs(isbn: isbn),
            regionalTitles: [:]
        )
    }
}
