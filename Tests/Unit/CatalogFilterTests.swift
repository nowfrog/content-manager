import Foundation
import Testing
@testable import ContentManager

@MainActor
struct CatalogFilterTests {
    private func item(_ title: String, section: CatalogSection = .books, year: ItemYear = ItemYear.none,
                      status: ItemStatus? = nil, authors: [String] = [], language: String = "") -> CatalogItem {
        let item = CatalogItem(section: section, title: title)
        item.year = year
        if let status { item.status = status }
        item.authors = authors
        item.language = language
        return item
    }

    private func values(_ dimension: FilterDimension, _ items: [CatalogItem]) -> [FilterValue] {
        CatalogFilter.values(for: dimension, in: items)
    }

    @Test func yearValuesCountMoviesAndShowsTogether() {
        let items = [item("A", section: .movies, year: .year(2026)), item("B", section: .tvShows, year: .year(2026))]
        let found = values(.year, items)
        #expect(found.map(\.key) == ["2026"])
        #expect(found.map(\.count) == [2])
    }

    @Test func crossSectionValuesIgnoreCase() {
        let movie = item("A", section: .movies)
        movie.directors = ["Ada Vance"]
        let show = item("B", section: .tvShows)
        show.directors = ["ada vance"]
        let found = values(.field(.directors), [movie, show])
        #expect(found.map(\.display) == ["Ada Vance"])
        #expect(found.map(\.count) == [2])
    }

    @Test func releaseDateValuesKeepTBAAndUnassigned() {
        let items = [
            item("A", section: .movies, year: .tba), item("B", section: .tvShows, year: .tba),
            item("C", section: .movies),
        ]
        let found = values(.year, items)
        #expect(found.map(\.display) == ["Unassigned", "TBA"])
        #expect(found.map(\.count) == [1, 2])
    }

    @Test func browseDimensionsPerSection() {
        for section in [CatalogSection.books, .comics, .mangas] {
            #expect(section.browseDimensions == [.field(.series), .field(.authors), .field(.language), .year])
            #expect(section.browseDimensions.map { section.browseTitle(for: $0) }
                    == ["Series", "Author", "Language", "Date Published"])
            #expect(section.browseSections == [section])
        }
        for section in [CatalogSection.movies, .tvShows] {
            #expect(section.browseDimensions == [.field(.directors), .field(.actors), .year])
            #expect(section.browseDimensions.map { section.browseTitle(for: $0) }
                    == ["Directors", "Actors", "Release Date"])
            #expect(section.browseSections == [.movies, .tvShows])
        }
        #expect(CatalogSection.videogames.browseDimensions == [.field(.platform), .field(.region), .year])
        #expect(CatalogSection.videogames.browseDimensions.map { CatalogSection.videogames.browseTitle(for: $0) }
                == ["Platform", "Region", "Release Date"])
        #expect(CatalogSection.videogames.browseSections == [.videogames])
    }

    @Test func onlyStatusValuesCarryAStatus() {
        // The status is what a value's row takes its color from.
        let items = [item("A", status: .read, language: "read"), item("B", status: .unread)]
        #expect(values(.status, items).map { $0.status(in: .status) } == [.unread, .read])
        #expect(values(.field(.language), items).allSatisfy { $0.status(in: .field(.language)) == nil })
    }

    @Test func dimensionsFollowSectionFields() {
        #expect(FilterDimension.all(for: .books).map(\.title)
                == ["Status", "Year", "Authors", "Series", "Volume", "Language"])
        #expect(FilterDimension.all(for: .movies).map(\.title) == ["Status", "Year", "Directors", "Actors"])
        #expect(FilterDimension.all(for: .videogames).map(\.title) == ["Status", "Year", "Platform", "Region"])
    }

    @Test func valuesGroupCaseAndWhitespaceInsensitively() {
        let items = ["Akira Toriyama", "akira toriyama ", "AKIRA TORIYAMA"].map { item($0, authors: [$0]) }
        let found = values(.field(.authors), items)
        #expect(found.count == 1)
        #expect(found.first?.count == 3)
        #expect(found.first?.display == "Akira Toriyama")
    }

    @Test func valuesGroupAccentsAndSortAlphabetically() {
        let items = ["Zola", "Émile", "emile", "bob"].map { item($0, authors: [$0]) }
        let found = values(.field(.authors), items)
        #expect(found.map(\.display) == ["bob", "Émile", "Zola"])
        #expect(found.map(\.count) == [1, 2, 1])
    }

    @Test func unassignedCountsItemsWithoutValue() {
        let items = [
            item("A", language: "English"),
            item("B"),
            item("C", language: "   "),
        ]
        let found = values(.field(.language), items)
        #expect(found.map(\.display) == ["Unassigned", "English"])
        #expect(found.map(\.count) == [2, 1])

        var filter = CatalogFilter()
        filter.select(found[0], for: .field(.language))
        #expect(filter.apply(items).map(\.title) == ["B", "C"])
    }

    @Test func yearValuesNewestFirstThenTBA() {
        let items = [
            item("A", year: .year(1990)), item("B", year: .tba), item("C", year: .year(2020)),
            item("D"), item("E", year: .year(2020)),
        ]
        let found = values(.year, items)
        #expect(found.map(\.display) == ["Unassigned", "2020", "1990", "TBA"])
        #expect(found.map(\.count) == [1, 2, 1, 1])
    }

    @Test func multiValueFieldCountsItemOncePerValue() {
        let items = [
            item("A", authors: ["Ann", "ann ", "Ben", " "]),
            item("B", authors: ["Ben"]),
            item("C", authors: ["  "]),
        ]
        let found = values(.field(.authors), items)
        #expect(found.map(\.display) == ["Unassigned", "Ann", "Ben"])
        #expect(found.map(\.count) == [1, 1, 2])
    }

    @Test func applyCombinesDimensionsWithAnd() {
        let items = [
            item("Both", status: .read, authors: ["Ann", "Ben"]),
            item("Status only", status: .read, authors: ["Cy"]),
            item("Author only", status: .unread, authors: ["Ben"]),
        ]
        var filter = CatalogFilter()
        #expect(filter.apply(items).count == 3)

        for value in values(.status, items) where value.display == "Read" { filter.select(value, for: .status) }
        for value in values(.field(.authors), items) where value.display == "Ben" { filter.select(value, for: .field(.authors)) }
        #expect(filter.apply(items).map(\.title) == ["Both"])
    }

    @Test func statusValuesFollowSectionOrder() {
        for section in CatalogSection.allCases {
            let items = section.statuses.reversed().map { item($0.title, section: section, status: $0) }
            #expect(values(.status, items).map(\.display) == section.statuses.map(\.title))
        }
    }

    @Test func filterMergesLongAndShortSpellings() {
        let items = ["Nintendo 3DS", "3DS", "Example Console"].map { name in
            let game = item(name, section: .videogames)
            game.platform = name
            return game
        }
        let found = values(.field(.platform), items)
        #expect(found.map(\.display) == ["3DS", "Example Console"])
        #expect(found.map(\.count) == [2, 1])

        var filter = CatalogFilter()
        filter.select(found[0], for: .field(.platform))
        #expect(filter.apply(items).map(\.title) == ["Nintendo 3DS", "3DS"])
    }

    @Test func regionValuesUseRegionTitles() {
        let japan = item("A", section: .videogames)
        japan.region = .japan
        let none = item("B", section: .videogames)
        #expect(values(.field(.region), [japan, none]).map(\.display) == ["Unassigned", "NTSC-J"])
    }

    @Test func selectionKeepsItsTextWhenNothingMatches() throws {
        let book = item("A", authors: ["Ann Leckie"])
        var filter = CatalogFilter()
        for value in values(.field(.authors), [book]) { filter.select(value, for: .field(.authors)) }
        for value in values(.status, [book]) { filter.select(value, for: .status) }

        // An edit can remove the last item that had the picked values.
        book.authors = []
        book.status = .read
        #expect(filter.apply([book]).isEmpty)
        #expect(filter.selections[.field(.authors)]?.display == "Ann Leckie")
        #expect(filter.selections[.status]?.display == "Unread")

        var unassigned = CatalogFilter()
        for value in values(.field(.language), [book]) { unassigned.select(value, for: .field(.language)) }
        #expect(unassigned.selections[.field(.language)]?.display == "Unassigned")
    }

}
