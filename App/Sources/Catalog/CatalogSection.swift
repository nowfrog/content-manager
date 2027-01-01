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
    /// Library tile gradient, top-leading → bottom-trailing.
    var tileColors: (Color, Color) {
        switch self {
        case .books: (Self.rgb(0xf2a23a), Self.rgb(0x7a4a06))
        case .comics: (Color(red: 1.00, green: 0.30, blue: 0.30), Color(red: 0.70, green: 0.05, blue: 0.18))
        case .mangas: (Color(red: 1.00, green: 0.42, blue: 0.70), Color(red: 0.72, green: 0.10, blue: 0.55))
        case .movies: (Self.rgb(0xe0533f), Self.rgb(0x6b1a10))
        case .tvShows: (Self.rgb(0x3d7bff), Self.rgb(0x122a6e))
        case .videogames: (Self.rgb(0x34c759), Self.rgb(0x0e4a25))
        }
    }

    private static func rgb(_ hex: UInt32) -> Color {
        Color(.sRGB,
              red: Double((hex >> 16) & 0xff) / 255,
              green: Double((hex >> 8) & 0xff) / 255,
              blue: Double(hex & 0xff) / 255)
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
        case .books, .comics, .mangas: [.upcoming, .unread, .beingRead, .read]
        case .movies, .tvShows: [.upcoming, .didntWatch, .watching, .watched]
        case .videogames: [.upcoming, .backlog, .playing, .played]
        }
    }

    /// The status of an item that is out and not started yet.
    var releasedStatus: ItemStatus {
        switch self {
        case .books, .comics, .mangas: .unread
        case .movies, .tvShows: .didntWatch
        case .videogames: .backlog
        }
    }

    func defaultStatus(for year: ItemYear, currentYear: Int) -> ItemStatus {
        switch year {
        case .tba: .upcoming
        case .year(let y): y > currentYear ? .upcoming : releasedStatus
        case .none: releasedStatus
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
