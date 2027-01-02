import Testing
@testable import ContentManager

@MainActor
struct GridGroupingTests {
    private func item(_ title: String, _ status: ItemStatus = .unread, year: ItemYear = ItemYear.none,
                      section: CatalogSection = .books) -> CatalogItem {
        let item = CatalogItem(section: section, title: title)
        item.status = status
        item.year = year
        return item
    }

    /// Each group's header and titles, in order.
    private func layout(_ grouping: GridGrouping, _ items: [CatalogItem]) -> [String] {
        grouping.groups(items).map { "\($0.title ?? "-"): \($0.items.map(\.title).joined(separator: ", "))" }
    }

    private func yearScope(_ display: String) -> CatalogScope {
        CatalogScope(sections: [.movies, .tvShows], primary: .movies, title: display, presetDimension: .year,
                     preset: CatalogFilter.Selection(key: display, display: display))
    }

    @Test func bookAllGroupsBeingReadReadUnreadThenUpcoming() {
        for section in [CatalogSection.books, .comics, .mangas] {
            #expect(GridGrouping.forScope(CatalogScope(section: section))
                    == .byStatus([.beingRead, .read, .unread, .upcoming]))
        }
        let items = [
            item("Zeta", .unread), item("Delta", .upcoming), item("beta", .read), item("Omega", .beingRead),
            item("Alpha", .read), item("éclair", .beingRead), item("Gamma", .unread),
        ]
        #expect(layout(GridGrouping.forScope(CatalogScope(section: .books)), items) == [
            "Being Read: éclair, Omega",
            "Read: Alpha, beta",
            "Unread: Gamma, Zeta",
            "Upcoming: Delta",
        ])
    }

    @Test func upcomingGroupOnlyWhenPresent() {
        let grouping = GridGrouping.forScope(CatalogScope(section: .mangas))
        let items = [item("Beta", .unread, section: .mangas), item("Alpha", .read, section: .mangas)]
        #expect(layout(grouping, items) == ["Read: Alpha", "Unread: Beta"])
        #expect(grouping.groups([]).isEmpty)
    }

    @Test func movieAllIsOneAlphabeticalGroup() {
        for section in [CatalogSection.movies, .tvShows, .videogames] {
            #expect(GridGrouping.forScope(CatalogScope(section: section)) == .alphabetical)
        }
        let items = [
            item("Zeta", .watched, section: .movies), item("alpha", .didntWatch, section: .movies),
            item("Beta", .upcoming, section: .movies),
        ]
        let groups = GridGrouping.alphabetical.groups(items)
        #expect(groups.count == 1)
        #expect(groups.first?.title == nil)
        #expect(groups.first?.items.map(\.title) == ["alpha", "Beta", "Zeta"])
        #expect(GridGrouping.alphabetical.groups([]).isEmpty)
    }

    @Test func yearScopeHeadersNewestFirst() {
        #expect(GridGrouping.forScope(yearScope("2001")) == .byYear)
        let items = [
            item("Bare"), item("Old B", year: .year(1990)), item("Announced", year: .tba),
            item("New", year: .year(2001)), item("Old A", year: .year(1990)),
        ]
        let groups = GridGrouping.byYear.groups(items)
        #expect(layout(.byYear, items) == [
            "2001: New",
            "1990: Old A, Old B",
            "TBA: Announced",
            "Unassigned: Bare",
        ])
        #expect(Set(groups.map(\.id)).count == groups.count)
    }

    @Test func statusScopeIsAlphabetical() {
        #expect(GridGrouping.forScope(CatalogScope(section: .books, status: .read)) == .alphabetical)
        let author = CatalogScope(sections: [.books], primary: .books, title: "An Author",
                                  presetDimension: .field(.authors),
                                  preset: CatalogFilter.Selection(key: "an author", display: "An Author"))
        #expect(GridGrouping.forScope(author) == .alphabetical)
    }
}
