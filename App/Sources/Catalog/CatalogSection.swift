import Foundation

enum CatalogSection: String, CaseIterable, Identifiable, Codable, Sendable {
    case books, comics, mangas, movies, tvShows, videogames

    var id: String { rawValue }

    var title: String {
        switch self {
        case .books: "Books"
        case .comics: "Comics"
        case .mangas: "Mangas"
        case .movies: "Movies"
        case .tvShows: "TV Shows"
        case .videogames: "Videogames"
        }
    }

    var systemImage: String {
        switch self {
        case .books: "book"
        case .comics: "book.pages"
        case .mangas: "character.book.closed"
        case .movies: "film"
        case .tvShows: "tv"
        case .videogames: "gamecontroller"
        }
    }
}
