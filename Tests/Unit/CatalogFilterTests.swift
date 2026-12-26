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

    @Test func regionValuesUseRegionTitles() {
        let japan = item("A", section: .videogames)
        japan.region = .japan
        let none = item("B", section: .videogames)
        #expect(values(.field(.region), [japan, none]).map(\.display) == ["Unassigned", "JAPAN"])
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
