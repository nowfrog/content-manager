import Foundation
import SwiftUI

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

    /// The name of one item of the section.
    var singularTitle: String {
        switch self {
        case .books: "Book"
        case .comics: "Comic"
        case .mangas: "Manga"
        case .movies: "Movie"
        case .tvShows: "TV Show"
        case .videogames: "Videogame"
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

extension CatalogSection {
    /// Library tile gradient, top-leading → bottom-trailing. Vivid, dark enough at the
    /// bottom-left for the white title to stay legible.
    var tileColors: (Color, Color) {
        switch self {
        case .books: (Color(red: 1.00, green: 0.62, blue: 0.20), Color(red: 0.60, green: 0.30, blue: 0.08))
        case .comics: (Color(red: 1.00, green: 0.30, blue: 0.30), Color(red: 0.70, green: 0.05, blue: 0.18))
        case .mangas: (Color(red: 1.00, green: 0.42, blue: 0.70), Color(red: 0.72, green: 0.10, blue: 0.55))
        case .movies: (Color(red: 1.00, green: 0.42, blue: 0.18), Color(red: 0.62, green: 0.08, blue: 0.06))
        case .tvShows: (Color(red: 0.25, green: 0.58, blue: 1.00), Color(red: 0.24, green: 0.18, blue: 0.72))
        case .videogames: (Color(red: 0.24, green: 0.82, blue: 0.40), Color(red: 0.05, green: 0.42, blue: 0.20))
        }
    }
}

enum ManualField: String, CaseIterable, Sendable {
    case authors, series, volume, language, directors, actors, platform, region

    var title: String {
        switch self {
        case .authors: "Authors"
        case .series: "Series"
        case .volume: "Volume"
        case .language: "Language"
        case .directors: "Directors"
        case .actors: "Actors"
        case .platform: "Platform"
        case .region: "Region"
        }
    }
}

extension CatalogSection {
    var statuses: [ItemStatus] {
        switch self {
        case .books, .comics, .mangas: [.unread, .beingRead, .read]
        case .movies: [.didntWatch, .watched]
        case .tvShows: [.didntWatch, .watching, .watched]
        case .videogames: [.upcoming, .backlog, .playing, .played]
        }
    }

    func defaultStatus(for year: ItemYear, currentYear: Int) -> ItemStatus {
        guard self == .videogames else { return statuses[0] }
        switch year {
        case .tba: return .upcoming
        case .year(let y): return y > currentYear ? .upcoming : .backlog
        case .none: return .backlog
        }
    }

    var manualFields: [ManualField] {
        switch self {
        case .books, .comics, .mangas: [.authors, .series, .volume, .language]
        case .movies, .tvShows: [.directors, .actors]
        case .videogames: [.platform, .region]
        }
    }
}
