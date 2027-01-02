import Testing
@testable import ContentManager

@MainActor
struct CatalogValueEditorTests {
    private func item(_ title: String, section: CatalogSection = .movies, directors: [String] = [],
                      actors: [String] = [], series: String = "") -> CatalogItem {
        let item = CatalogItem(section: section, title: title)
        item.directors = directors
        item.actors = actors
        item.series = series
        return item
    }

    @Test func renameAcrossMoviesAndShows() {
        let movie = item("A", directors: ["Sample Director"])
        let show = item("B", section: .tvShows, directors: ["sample director", "Other Director"])
        let untouched = item("C", directors: ["Other Director"])
        let changed = CatalogValueEditor.rename(key: "sample director", to: "  New   Director ",
                                                dimension: .field(.directors), in: [movie, show, untouched])
        #expect(changed == 2)
        #expect(movie.directors == ["New Director"])
        #expect(show.directors == ["New Director", "Other Director"])
        #expect(untouched.directors == ["Other Director"])
    }

    @Test func renameIntoAnExistingValueMergesWithoutDuplicates() {
        let movie = item("A", directors: ["Example Director", "sample director"])
        let changed = CatalogValueEditor.rename(key: "sample director", to: "Example Director",
                                                dimension: .field(.directors), in: [movie])
        #expect(changed == 1)
        #expect(movie.directors == ["Example Director"])
        #expect(CatalogFilter.values(for: .field(.directors), in: [movie]).map(\.count) == [1])
    }

    @Test func renameSeriesText() {
        let first = item("A", section: .comics, series: "Sample Série")
        let second = item("B", section: .comics, series: "sample serie")
        let other = item("C", section: .comics, series: "Other Series")
        let changed = CatalogValueEditor.rename(key: "sample serie", to: "Example Series",
                                                dimension: .field(.series), in: [first, second, other])
        #expect(changed == 2)
        #expect([first, second, other].map(\.series) == ["Example Series", "Example Series", "Other Series"])
    }

    @Test func removeDeletesOnlyTheValue() {
        let movie = item("A", actors: ["Sample Actor", "Other Actor"])
        let show = item("B", section: .tvShows, actors: ["SAMPLE ACTOR"])
        let series = item("C", section: .comics, series: "Sample Series")
        let items = [movie, show]
        #expect(CatalogValueEditor.remove(key: "sample actor", dimension: .field(.actors), in: items) == 2)
        #expect(movie.actors == ["Other Actor"])
        #expect(show.actors.isEmpty)
        #expect(items.map(\.title) == ["A", "B"])
        #expect(CatalogValueEditor.remove(key: "sample series", dimension: .field(.series), in: [series]) == 1)
        #expect(series.series == "")
    }

    @Test func onlyFourDimensionsAreEditable() {
        let editable: [FilterDimension] = [.field(.authors), .field(.series), .field(.directors), .field(.actors)]
        let others: [FilterDimension] = [.status, .year, .field(.volume), .field(.language),
                                         .field(.platform), .field(.region)]
        #expect(editable.allSatisfy { CatalogValueEditor.isEditable($0) })
        #expect(others.allSatisfy { !CatalogValueEditor.isEditable($0) })
        #expect(editable.map(\.singularTitle) == ["Author", "Series", "Director", "Actor"])
    }

    @Test func unassignedVisibilityIsKeptPerSectionAndDimension() {
        #expect(UnassignedVisibility.key(section: .tvShows, dimension: .field(.directors))
                == "unassigned.tvShows.directors")
        #expect(UnassignedVisibility.key(section: .books, dimension: .year) == "unassigned.books.year")
    }
}
