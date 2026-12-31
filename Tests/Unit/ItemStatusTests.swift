import Testing
import Foundation
@testable import ContentManager

@Test func statusesPerSection() {
    #expect(CatalogSection.books.statuses.map(\.title) == ["Unread", "Being Read", "Read"])
    #expect(CatalogSection.movies.statuses.map(\.title) == ["Didn't Watch", "Watched"])
    #expect(CatalogSection.tvShows.statuses.map(\.title) == ["Didn't Watch", "Watching", "Watched"])
    #expect(CatalogSection.videogames.statuses.map(\.title) == ["Upcoming", "Backlog", "Playing", "Played"])
}

@Test func defaultStatus() {
    #expect(CatalogSection.comics.defaultStatus(for: ItemYear.none, currentYear: 2026) == .unread)
    #expect(CatalogSection.tvShows.defaultStatus(for: .year(2020), currentYear: 2026) == .didntWatch)
    #expect(CatalogSection.videogames.defaultStatus(for: .tba, currentYear: 2026) == .upcoming)
    #expect(CatalogSection.videogames.defaultStatus(for: .year(2027), currentYear: 2026) == .upcoming)
    #expect(CatalogSection.videogames.defaultStatus(for: .year(2026), currentYear: 2026) == .backlog)
    #expect(CatalogSection.videogames.defaultStatus(for: ItemYear.none, currentYear: 2026) == .backlog)
}

@Test func manualFieldsPerSection() {
    #expect(CatalogSection.mangas.manualFields == [.authors, .series, .volume, .language])
    #expect(CatalogSection.movies.manualFields == [.directors, .actors])
    #expect(CatalogSection.videogames.manualFields == [.platform, .region])
}

@Test func regionTitles() {
    #expect(GameRegion.allCases.map(\.title) == ["PAL", "NTSC", "JAPAN"])
}

@Test func toneForEveryStatus() {
    let expected: [ItemStatus: StatusTone] = [
        .unread: .red, .didntWatch: .red, .backlog: .red,
        .beingRead: .yellow, .watching: .yellow, .playing: .yellow,
        .read: .green, .watched: .green, .played: .green,
        .upcoming: .blue,
    ]
    #expect(expected.count == ItemStatus.allCases.count)
    for status in ItemStatus.allCases {
        #expect(status.tone == expected[status], "\(status.rawValue)")
    }
}
