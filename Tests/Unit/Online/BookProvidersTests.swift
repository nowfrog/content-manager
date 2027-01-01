import Foundation
import Testing
@testable import ContentManager

private let openLibrary = "https://openlibrary.org/search.json"
private let openLibraryFields = "fields=key,title,first_publish_year,cover_i,isbn&limit=20"
private let openSearchURL = "\(openLibrary)?q=Example%20Book&\(openLibraryFields)"
private let openISBNURL = "\(openLibrary)?isbn=9780000000002&\(openLibraryFields)"
private let google = "https://www.googleapis.com/books/v1/volumes"
private let googleSearchURL = "\(google)?q=Example%20Book&maxResults=20"
private let googleISBNURL = "\(google)?q=isbn:9780000000002&maxResults=20"

private func books(_ http: StubHTTPClient) -> BookSearchProvider {
    BookSearchProvider(primary: OpenLibraryProvider(http: http), fallback: GoogleBooksProvider(http: http))
}

/// Neither book source takes a key: plain GETs with no headers and no body.
private func expectPlainGET(_ http: StubHTTPClient, _ urls: [String]) async {
    #expect(await http.urls == urls)
    for request in await http.requests {
        #expect(request.httpMethod == "GET")
        #expect((request.allHTTPHeaderFields ?? [:]).isEmpty)
        #expect(request.httpBody == nil)
    }
}

@Test func openLibraryParsesSearchAndISBN() async throws {
    let http = StubHTTPClient([
        openSearchURL: [.init(fixture: "openlibrary/search.json")],
        openISBNURL: [.init(fixture: "openlibrary/isbn.json")],
    ])
    let provider = OpenLibraryProvider(http: http)
    let found = try await provider.search("Example Book")
    let byISBN = try await provider.lookup(isbn: "9780000000002")

    try #require(found.count == 2)
    #expect(found[0].id == "openlibrary:/works/OL900001W")
    #expect(found[0].title == "Example Book")
    #expect(found[0].year == .year(2019))
    #expect(found[0].releaseDay == nil)
    #expect(found[0].coverURL == URL(string: "https://covers.openlibrary.org/b/id/800001-M.jpg"))
    #expect(found[0].ids.isbn == "9780000000002")
    #expect(found[0].catalogKey == "isbn:9780000000002")
    #expect(found[1].year == ItemYear.none)
    #expect(found[1].coverURL == nil)
    #expect(found[1].ids.isbn == nil)
    // A lookup keeps the ISBN that was asked for, not another edition's.
    #expect(byISBN.map(\.ids.isbn) == ["9780000000002"])
    #expect(byISBN.first?.title == "Example Book")
    await expectPlainGET(http, [openSearchURL, openISBNURL])
}

@Test func googleBooksParsesVolumes() async throws {
    let http = StubHTTPClient([
        googleSearchURL: [.init(fixture: "googlebooks/volumes.json")],
        googleISBNURL: [.init(fixture: "googlebooks/isbn.json")],
    ])
    let provider = GoogleBooksProvider(http: http)
    let found = try await provider.search("Example Book")
    let byISBN = try await provider.lookup(isbn: "9780000000002")

    try #require(found.count == 2)
    #expect(found[0].id == "googlebooks:example-volume-1")
    #expect(found[0].title == "Example Manga")
    #expect(found[0].year == .year(2019))
    #expect(found[0].releaseDay == nil)
    #expect(found[0].coverURL == URL(string: "https://books.example.com/content?id=1&img=1"))
    #expect(found[0].ids.isbn == "9780000000002")
    #expect(found[1].year == ItemYear.none)
    #expect(found[1].coverURL == nil)
    #expect(found[1].ids.isbn == nil)
    #expect(byISBN.map(\.ids.isbn) == ["9780000000002"])
    #expect(byISBN.first?.year == .year(2019))
    await expectPlainGET(http, [googleSearchURL, googleISBNURL])
}

@Test func googleBooksWithoutItemsIsEmpty() async throws {
    let http = StubHTTPClient([googleSearchURL: [.init(fixture: "googlebooks/empty.json")]])

    #expect(try await GoogleBooksProvider(http: http).search("Example Book").isEmpty)
}

@Test func bookSearchKeepsOpenLibraryResults() async throws {
    let http = StubHTTPClient([openSearchURL: [.init(fixture: "openlibrary/search.json")]])
    let results = try await books(http).search("Example Book")

    #expect(results.first?.title == "Example Book")
    #expect(await http.urls == [openSearchURL])
}

@Test func bookSearchFallsBackWhenOpenLibraryIsEmpty() async throws {
    let http = StubHTTPClient([
        openSearchURL: [.init(fixture: "openlibrary/empty.json")],
        googleSearchURL: [.init(fixture: "googlebooks/volumes.json")],
        openISBNURL: [.init(fixture: "openlibrary/empty.json")],
        googleISBNURL: [.init(fixture: "googlebooks/isbn.json")],
    ])
    let found = try await books(http).search("Example Book")
    let byISBN = try await books(http).lookup(isbn: "9780000000002")

    #expect(found.first?.title == "Example Manga")
    #expect(byISBN.first?.title == "Example Manga")
    #expect(await http.urls == [openSearchURL, googleSearchURL, openISBNURL, googleISBNURL])
}

@Test func bookSearchFallsBackWhenOpenLibraryFails() async throws {
    let http = StubHTTPClient([
        openSearchURL: [.init(status: 503)],
        googleSearchURL: [.init(fixture: "googlebooks/volumes.json")],
    ])
    let results = try await books(http).search("Example Book")

    #expect(results.first?.title == "Example Manga")
    #expect(await http.urls == [openSearchURL, googleSearchURL])
}

@Test func bookSearchDoesNotFallBackWhenOffline() async {
    let http = StubHTTPClient(failure: URLError(.notConnectedToInternet))

    await #expect(throws: ProviderError.offline) {
        try await books(http).search("Example Book")
    }
    #expect(await http.urls == [openSearchURL])
}

@Test(arguments: [429, 503])
func bookSearchIsEmptyWhenOnlyTheFallbackIsUnavailable(status: Int) async throws {
    let http = StubHTTPClient([
        openSearchURL: [.init(fixture: "openlibrary/empty.json")],
        googleSearchURL: [.init(status: status)],
    ])

    #expect(try await books(http).search("Example Book").isEmpty)
    #expect(await http.urls == [openSearchURL, googleSearchURL])
}

@Test func bookSearchReportsTheFallbackWhenBothFail() async {
    let http = StubHTTPClient([
        openSearchURL: [.init(status: 503)],
        googleSearchURL: [.init(status: 429)],
    ])

    await #expect(throws: ProviderError.rateLimited) {
        try await books(http).search("Example Book")
    }
}

@Test func bookSearchDoesNotFallBackWhenCancelled() async {
    let http = StubHTTPClient(failure: URLError(.cancelled))
    let search = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        _ = try await books(http).search("Example Book")
    }

    await #expect(throws: ProviderError.server(0)) {
        try await search.value
    }
    #expect(await http.urls == [openSearchURL])
}
