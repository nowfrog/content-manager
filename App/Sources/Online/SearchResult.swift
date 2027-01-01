import Foundation

/// What an entry is called in the online catalogs.
struct OnlineIDs: Hashable, Sendable {
    var tmdb: Int?
    var imdb: String?
    var tvmaze: Int?
    var igdb: Int?
    var isbn: String?
}

/// One row of an online search.
struct SearchResult: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let year: ItemYear
    let releaseDay: ReleaseDay?
    let coverURL: URL?
    let platforms: [String]
    let ids: OnlineIDs
    let regionalTitles: [GameRegion: String]

    /// The online link that tells whether the catalog already has this entry.
    var catalogKey: String {
        if let tmdb = ids.tmdb { return "tmdb:\(tmdb)" }
        if let tvmaze = ids.tvmaze { return "tvmaze:\(tvmaze)" }
        if let igdb = ids.igdb { return "igdb:\(igdb)" }
        if let isbn = ids.isbn { return "isbn:\(isbn)" }
        return id
    }
}

/// A source the add screen can search.
protocol MetadataProvider: Sendable {
    func search(_ query: String) async throws(ProviderError) -> [SearchResult]
}
