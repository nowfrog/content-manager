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
