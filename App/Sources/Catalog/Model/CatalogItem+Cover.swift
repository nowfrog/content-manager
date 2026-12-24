extension CatalogItem {
    /// The creator line of a cover placeholder: authors, directors or platform, by section.
    var coverSubtitle: String {
        switch section {
        case .books, .comics, .mangas: authors.joined(separator: ", ")
        case .movies, .tvShows: directors.joined(separator: ", ")
        case .videogames: platform
        }
    }
}
