import Testing
@testable import ContentManager

@Test func sectionsAreTheSixInSpecOrder() {
    #expect(CatalogSection.allCases.map(\.title) ==
            ["Books", "Comics", "Mangas", "Movies", "TV Shows", "Videogames"])
}

@Test func everySectionHasAnSFSymbol() {
    for s in CatalogSection.allCases { #expect(!s.systemImage.isEmpty) }
}
