import Foundation
import Testing
@testable import ContentManager

@MainActor
struct CatalogSortTests {
    private func item(_ title: String, year: ItemYear = ItemYear.none, added: TimeInterval = 0,
                      section: CatalogSection = .books) -> CatalogItem {
        let item = CatalogItem(section: section, title: title)
        item.year = year
        item.dateAdded = Date(timeIntervalSince1970: added)
        return item
    }

    @Test func byTitleIgnoresCaseAndAccents() {
        let items = ["éclair", "Apple", "banana"].map { item($0) }
        #expect(CatalogSort.byTitle(items).map(\.title) == ["Apple", "banana", "éclair"])
    }

    /// Plain `<` would give Banana, apple, zebra, éclair.
    @Test func byTitleIsCaseAndAccentInsensitive() {
        let items = ["zebra", "éclair", "apple", "Banana"].map { item($0) }
        #expect(CatalogSort.byTitle(items).map(\.title) == ["apple", "Banana", "éclair", "zebra"])
    }

    @Test func equalTitlesComeOutInTheSameOrderForAnyInput() {
        let items = ["Beta", "alpha", "Gamma", "Same", "Same", "Same"].map { item($0, year: .year(2000)) }
        let expected = CatalogSort.byTitle(items).map(\.id)
        #expect(CatalogSort.byTitle(items.reversed()).map(\.id) == expected)
        for _ in 0..<20 {
            #expect(CatalogSort.byTitle(items.shuffled()).map(\.id) == expected)
        }
        #expect(expected[3].uuidString < expected[4].uuidString)
        #expect(expected[4].uuidString < expected[5].uuidString)
    }

    @Test func coverSubtitleIsTheSectionsCreatorField() {
        let book = item("Book")
        book.authors = ["First Author", "Second Author"]
        let movie = item("Movie", section: .movies)
        movie.directors = ["A Director"]
        let game = item("Game", section: .videogames)
        game.platform = "PC"
        #expect(book.coverSubtitle == "First Author, Second Author")
        #expect(movie.coverSubtitle == "A Director")
        #expect(game.coverSubtitle == "PC")
        #expect(item("Bare").coverSubtitle == "")
    }
}
