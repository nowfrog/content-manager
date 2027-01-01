import Testing
import Foundation
@testable import ContentManager

@Test func statusesPerSection() {
    let reading = ["Upcoming", "Unread", "Being Read", "Read"]
    for section in [CatalogSection.books, .comics, .mangas] {
        #expect(section.statuses.map(\.title) == reading)
    }
    let watching = ["Upcoming", "Didn't Watch", "Watching", "Watched"]
    #expect(CatalogSection.movies.statuses.map(\.title) == watching)
    #expect(CatalogSection.tvShows.statuses.map(\.title) == watching)
    #expect(CatalogSection.videogames.statuses.map(\.title) == ["Upcoming", "Backlog", "Playing", "Played"])
}

@Test func statusIcons() {
    let expected: [ItemStatus: String] = [
        .upcoming: "calendar.badge.clock",
        .unread: "book.closed", .beingRead: "bookmark", .read: "checkmark",
        .didntWatch: "video.slash", .watching: "popcorn", .watched: "video",
        .backlog: "tray", .playing: "gamecontroller", .played: "checkmark",
    ]
    #expect(expected.count == ItemStatus.allCases.count)
    for status in ItemStatus.allCases {
        #expect(status.systemImage == expected[status], "\(status.rawValue)")
    }
}

@Test func releasedStatusPerSection() {
    let expected: [CatalogSection: ItemStatus] = [
        .books: .unread, .comics: .unread, .mangas: .unread,
        .movies: .didntWatch, .tvShows: .didntWatch, .videogames: .backlog,
    ]
    for section in CatalogSection.allCases {
        #expect(section.releasedStatus == expected[section], "\(section.rawValue)")
    }
}

@Test func defaultStatus() {
    #expect(CatalogSection.comics.defaultStatus(for: ItemYear.none, currentYear: 2026) == .unread)
    #expect(CatalogSection.tvShows.defaultStatus(for: .year(2020), currentYear: 2026) == .didntWatch)
    #expect(CatalogSection.books.defaultStatus(for: .tba, currentYear: 2026) == .upcoming)
    #expect(CatalogSection.movies.defaultStatus(for: .year(2027), currentYear: 2026) == .upcoming)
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
    #expect(GameRegion.allCases.map(\.title) == ["PAL", "NTSC-U", "NTSC-J"])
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
