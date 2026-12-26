#if DEBUG
import Foundation
import SwiftData
import UIKit

extension CatalogStore {
    /// Deterministic sample data for previews and UI tests (no randomness, no covers).
    ///
    /// Per-section counts created (UI tests rely on them):
    ///   books 8, comics 7, mangas 9, movies 8, tvShows 9, videogames 10  (total 51)
    /// Per-status counts:
    ///   unread 7, beingRead 5, read 12, didntWatch 7, watching 3, watched 7,
    ///   upcoming 3, backlog 3, playing 2, played 2
    /// Authors "Akira Toriyama", "akira toriyama " and "AKIRA TORIYAMA" appear in mangas.
    @MainActor
    static func seedSample(into context: ModelContext) {
        var index = 0
        func add(_ section: CatalogSection, _ title: String, _ year: ItemYear, _ status: ItemStatus,
                 authors: [String] = [], series: String = "", volume: String = "", language: String = "",
                 directors: [String] = [], actors: [String] = [], platform: String = "", region: GameRegion? = nil,
                 notes: String = "") {
            let item = CatalogItem(section: section, title: title)
            item.year = year
            item.status = status
            item.authors = authors
            item.series = series
            item.volume = volume
            item.language = language
            item.directors = directors
            item.actors = actors
            item.platform = platform
            item.region = region
            item.notes = notes
            item.dateAdded = Date(timeIntervalSince1970: 1_700_000_000 + Double(index) * 3600)
            index += 1
            context.insert(item)
        }

        // Books (8): unread 3, beingRead 2, read 3
        add(.books, "Dune", .year(1965), .read, authors: ["Frank Herbert"], language: "English")
        add(.books, "Neuromancer", .year(1984), .read, authors: ["William Gibson"], language: "English")
        add(.books, "The Name of the Rose", .year(1980), .read, authors: ["Umberto Eco"], language: "Italian")
        add(.books, "Foundation", .year(1951), .beingRead, authors: ["Isaac Asimov"], language: "English")
        add(.books, "Snow Crash", .year(1992), .beingRead, authors: ["Neal Stephenson"], language: "English")
        add(.books, "Project Hail Mary", .year(2021), .unread, authors: ["Andy Weir"], language: "English")
        add(.books, "The Winds of Winter", .tba, .unread, authors: ["George R. R. Martin"], language: "English")
        add(.books, "Untitled Anthology", ItemYear.none, .unread, language: "English")

        // Comics (7): unread 2, beingRead 1, read 4
        add(.comics, "Watchmen", .year(1986), .read, authors: ["Alan Moore", "Dave Gibbons"], series: "Watchmen", language: "English")
        add(.comics, "Maus", .year(1991), .read, authors: ["Art Spiegelman"], language: "English")
        add(.comics, "Saga Vol. 1", .year(2012), .read, authors: ["Brian K. Vaughan"], series: "Saga", volume: "1", language: "English")
        add(.comics, "Saga Vol. 2", .year(2013), .read, authors: ["Brian K. Vaughan"], series: "Saga", volume: "2", language: "English")
        add(.comics, "Saga Vol. 3", .year(2014), .beingRead, authors: ["Brian K. Vaughan"], series: "Saga", volume: "3", language: "English")
        add(.comics, "Sandman Overture", .year(2015), .unread, authors: ["Neil Gaiman"], series: "Sandman", language: "English")
        add(.comics, "Unannounced Special", .tba, .unread, language: "English")

        // Mangas (9): unread 2, beingRead 2, read 5
        add(.mangas, "Dragon Ball Vol. 1", .year(1985), .read, authors: ["Akira Toriyama"], series: "Dragon Ball", volume: "1", language: "Italian")
        add(.mangas, "Dragon Ball Vol. 2", .year(1985), .read, authors: ["akira toriyama "], series: "Dragon Ball", volume: "2", language: "Italian")
        add(.mangas, "Dr. Slump Vol. 1", .year(1980), .read, authors: ["AKIRA TORIYAMA"], series: "Dr. Slump", volume: "1", language: "Italian")
        add(.mangas, "Berserk Vol. 1", .year(1990), .read, authors: ["Kentaro Miura"], series: "Berserk", volume: "1", language: "English")
        add(.mangas, "Berserk Vol. 2", .year(1991), .read, authors: ["Kentaro Miura"], series: "Berserk", volume: "2", language: "English")
        add(.mangas, "Vagabond Vol. 1", .year(1998), .beingRead, authors: ["Takehiko Inoue"], series: "Vagabond", volume: "1", language: "Japanese")
        add(.mangas, "Monster Vol. 1", .year(1994), .beingRead, authors: ["Naoki Urasawa"], series: "Monster", volume: "1", language: "Japanese")
        add(.mangas, "Akira Vol. 1", .year(1984), .unread, authors: ["Katsuhiro Otomo"], series: "Akira", volume: "1", language: "Italian")
        add(.mangas, "Oshi no Ko Vol. 1", ItemYear.none, .unread, authors: ["Aka Akasaka"], series: "Oshi no Ko", volume: "1", language: "Italian")

        // Movies (8): didntWatch 3, watched 5
        add(.movies, "Blade Runner", .year(1982), .watched, directors: ["Ridley Scott"], actors: ["Harrison Ford", "Rutger Hauer"])
        add(.movies, "Akira", .year(1988), .watched, directors: ["Katsuhiro Otomo"])
        add(.movies, "Spirited Away", .year(2001), .watched, directors: ["Hayao Miyazaki"])
        add(.movies, "Heat", .year(1995), .watched, directors: ["Michael Mann"], actors: ["Al Pacino", "Robert De Niro"])
        add(.movies, "Alien", .year(1979), .watched, directors: ["Ridley Scott"], actors: ["Sigourney Weaver"])
        add(.movies, "Dune: Part Three", .year(2026), .didntWatch, directors: ["Denis Villeneuve"], actors: ["Timothee Chalamet"])
        add(.movies, "Avengers: Secret Wars", .tba, .didntWatch)
        add(.movies, "Home Video Compilation", ItemYear.none, .didntWatch)

        // TV shows (9): didntWatch 4, watching 3, watched 2
        add(.tvShows, "Breaking Bad", .year(2008), .watched, directors: ["Vince Gilligan"], actors: ["Bryan Cranston"])
        add(.tvShows, "The Wire", .year(2002), .watched, actors: ["Dominic West"])
        add(.tvShows, "Severance", .year(2022), .watching, actors: ["Adam Scott"])
        add(.tvShows, "Andor", .year(2022), .watching, actors: ["Diego Luna"])
        add(.tvShows, "Dark", .year(2017), .watching, actors: ["Louis Hofmann"])
        add(.tvShows, "The Last of Us", .year(2023), .didntWatch, actors: ["Pedro Pascal"])
        add(.tvShows, "Paper Lantern Harbor", .year(2026), .didntWatch)
        add(.tvShows, "Winds of Winter Series", .tba, .didntWatch)
        add(.tvShows, "Local Documentary", ItemYear.none, .didntWatch)

        // Videogames (10): upcoming 3, backlog 3, playing 2, played 2
        add(.videogames, "Metroid Prime 4", .year(2025), .played, platform: "Nintendo Switch", region: .pal)
        add(.videogames, "Fire Emblem: Three Houses", .year(2019), .played, platform: "Nintendo Switch", region: .japan)
        add(.videogames, "Elden Ring", .year(2022), .playing, platform: "PlayStation 5", region: .pal)
        add(.videogames, "Hades II", .year(2025), .playing, platform: "PC")
        add(.videogames, "Persona 5 Royal", .year(2019), .backlog, platform: "PlayStation 4", region: .ntsc)
        add(.videogames, "Chrono Trigger", .year(1995), .backlog, platform: "Super Nintendo", region: .japan,
            notes: "Sample note that the item screen does not show.")
        add(.videogames, "Starfield", ItemYear.none, .backlog, platform: "Xbox Series X")
        add(.videogames, "Hollow Knight: Silksong", .tba, .upcoming, platform: "Nintendo Switch", region: .pal)
        add(.videogames, "Grand Theft Auto VI", .year(2027), .upcoming, platform: "PlayStation 5", region: .ntsc)
        add(.videogames, "Unannounced RPG", .tba, .upcoming, platform: "PC")
    }

    /// Gives two seeded books generated solid-colour covers that are not 2:3:
    /// "Dune" a tall one (1:2) and "Neuromancer" a wide one (3:2). Only for UI tests.
    @MainActor
    static func seedCovers(into context: ModelContext, coverStore: CoverStore) async throws {
        let covers: [(title: String, size: CGSize, color: UIColor)] = [
            ("Dune", CGSize(width: 500, height: 1000), .systemOrange),
            ("Neuromancer", CGSize(width: 900, height: 600), .systemTeal),
        ]
        let items = try context.fetch(FetchDescriptor<CatalogItem>())
        for cover in covers {
            guard let item = items.first(where: { $0.title == cover.title }) else { continue }
            let (size, color) = (cover.size, cover.color)
            // Encoding stays off the main actor, as everywhere else.
            item.coverFileName = try await Task.detached {
                try coverStore.save(imageData: solidImage(size: size, color: color))
            }.value
        }
        try context.save()
    }

    /// Two made-up issues, inserted oldest first. Only for UI tests.
    @MainActor
    static func seedIssues(into context: ModelContext) {
        for (index, age) in ["older", "newer"].enumerated() {
            let issue = CatalogIssue(kind: "import", title: "Fixture \(age.capitalized) Issue",
                                     detail: "Fixture detail of the \(age) issue")
            issue.createdAt = Date(timeIntervalSince1970: 1_700_000_000 + Double(index) * 3600)
            context.insert(issue)
        }
    }

    nonisolated private static func solidImage(size: CGSize, color: UIColor) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            color.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }
}
#endif
