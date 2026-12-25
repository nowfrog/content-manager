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

    @Test func sortTitlesAreInEnglish() {
        #expect(CatalogSort.allCases.map(\.title) == ["Title", "Year", "Date Added"])
    }

    @Test func sortByTitleIgnoresCaseAndAccents() {
        let items = ["éclair", "Apple", "banana"].map { item($0) }
        #expect(CatalogSort.title.sorted(items, ascending: true).map(\.title) == ["Apple", "banana", "éclair"])
        #expect(CatalogSort.title.sorted(items, ascending: false).map(\.title) == ["éclair", "banana", "Apple"])
    }

    /// Plain `<` would give Banana, apple, zebra, éclair.
    @Test func sortByTitleIsCaseAndAccentInsensitive() {
        let items = ["zebra", "éclair", "apple", "Banana"].map { item($0) }
        #expect(CatalogSort.title.sorted(items, ascending: true).map(\.title) == ["apple", "Banana", "éclair", "zebra"])
        #expect(CatalogSort.title.sorted(items, ascending: false).map(\.title) == ["zebra", "éclair", "Banana", "apple"])
    }

    @Test func sortByYearPutsTBAThenNoneLast() {
        let items = [
            item("Unknown"),
            item("Announced", year: .tba),
            item("Newer", year: .year(2001)),
            item("Older B", year: .year(1990)),
            item("Older A", year: .year(1990)),
        ]
        #expect(CatalogSort.year.sorted(items, ascending: true).map(\.title)
                == ["Older A", "Older B", "Newer", "Announced", "Unknown"])
    }

    /// Descending: TBA is the most recent, a missing year stays last, ties stay alphabetical.
    @Test func sortByYearDescendingKeepsNoneLast() {
        let items = [
            item("Unknown"),
            item("Older B", year: .year(1990)),
            item("Announced", year: .tba),
            item("Older A", year: .year(1990)),
            item("Newer", year: .year(2001)),
        ]
        #expect(CatalogSort.year.sorted(items, ascending: false).map(\.title)
                == ["Announced", "Newer", "Older A", "Older B", "Unknown"])
    }

    @Test func sortByDateAddedNewestFirst() {
        let items = [item("Middle", added: 200), item("Oldest", added: 100), item("Newest", added: 300)]
        #expect(CatalogSort.dateAdded.sorted(items, ascending: false).map(\.title) == ["Newest", "Middle", "Oldest"])
        #expect(CatalogSort.dateAdded.sorted(items, ascending: true).map(\.title) == ["Oldest", "Middle", "Newest"])
    }

    @Test(arguments: CatalogSort.allCases, [true, false])
    func equalKeysComeOutInTheSameOrderForAnyInput(sort: CatalogSort, ascending: Bool) {
        let items = ["Beta", "alpha", "Gamma", "Same", "Same", "Same"].map { item($0, year: .year(2000)) }
        let expected = sort.sorted(items, ascending: ascending).map(\.id)
        #expect(sort.sorted(items.reversed(), ascending: ascending).map(\.id) == expected)
        for _ in 0..<20 {
            #expect(sort.sorted(items.shuffled(), ascending: ascending).map(\.id) == expected)
        }
    }

    /// Items added at the same moment run by title, then `id`, in both directions.
    @Test(arguments: [true, false])
    func equalDatesAreOrderedByTitleThenID(ascending: Bool) {
        let items = ["Same", "beta", "Same", "Alpha"].map { item($0, added: 100) }
        let sorted = CatalogSort.dateAdded.sorted(items, ascending: ascending)
        #expect(sorted.map(\.title) == ["Alpha", "beta", "Same", "Same"])
        #expect(sorted[2].id.uuidString < sorted[3].id.uuidString)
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
