import Testing
@testable import ContentManager

@MainActor
struct CatalogScopeTests {
    private func item(_ section: CatalogSection, _ status: ItemStatus, year: ItemYear = ItemYear.none) -> CatalogItem {
        let item = CatalogItem(section: section, title: "Invented")
        item.status = status
        item.year = year
        return item
    }

    @Test func statusPresetMatchesOnlyThatStatusOfItsSection() {
        let scope = CatalogScope(section: .videogames, status: .backlog)
        #expect(scope.sections == [.videogames])
        #expect(scope.primary == .videogames)
        #expect(scope.title == "Backlog")
        #expect(scope.presetDimension == .status)
        #expect(scope.preset == CatalogFilter.Selection(key: "backlog", display: "Backlog"))
        #expect(scope.matches(item(.videogames, .backlog)))
        #expect(!scope.matches(item(.videogames, .played)))
        // The same status in another section.
        #expect(!scope.matches(item(.books, .backlog)))
    }

    @Test func withoutPresetEveryItemOfTheSectionMatches() {
        let scope = CatalogScope(section: .books)
        #expect(scope.title == "Books")
        #expect(scope.primary == .books)
        #expect(scope.preset == nil)
        #expect(scope.presetDimension == nil)
        for status in CatalogSection.books.statuses { #expect(scope.matches(item(.books, status))) }
        #expect(!scope.matches(item(.comics, .unread)))
    }

    @Test func onlyAStatusScopeHasAPresetStatus() {
        #expect(CatalogScope(section: .videogames, status: .playing).presetStatus == .playing)
        #expect(CatalogScope(section: .videogames).presetStatus == nil)
        let year = CatalogScope(sections: [.videogames], primary: .videogames, title: "2001",
                                presetDimension: .year,
                                preset: CatalogFilter.Selection(key: "2001", display: "2001"))
        #expect(year.presetStatus == nil)
    }

    @Test func twoSectionsMatchBothWithThePreset() {
        let scope = CatalogScope(sections: [.movies, .tvShows], primary: .tvShows, title: "2001",
                                 presetDimension: .year,
                                 preset: CatalogFilter.Selection(key: "2001", display: "2001"))
        #expect(scope.primary == .tvShows)
        #expect(scope.matches(item(.movies, .watched, year: .year(2001))))
        #expect(scope.matches(item(.tvShows, .watching, year: .year(2001))))
        #expect(!scope.matches(item(.movies, .watched, year: .year(2002))))
        #expect(!scope.matches(item(.books, .read, year: .year(2001))))
    }
}
