import Testing
import UIKit
@testable import ContentManager

@Test func sectionsAreTheSixInSpecOrder() {
    #expect(CatalogSection.allCases.map(\.title) ==
            ["Books", "Comics", "Mangas", "Movies", "TV Shows", "Videogames"])
}

@Test func everySectionHasAnSFSymbol() {
    for s in CatalogSection.allCases { #expect(!s.systemImage.isEmpty) }
}

@Test func everyTileSymbolExistsInSFSymbols() {
    for s in CatalogSection.allCases {
        let art = SectionArt.art(for: s)
        for name in [art.backdrop, art.hero, art.accent] {
            #expect(UIImage(systemName: name) != nil, "missing tile symbol \(name)")
        }
    }
}

@Test func singularTitlesNameOneItem() {
    #expect(CatalogSection.allCases.map(\.singularTitle)
            == ["Book", "Comic", "Manga", "Movie", "TV Show", "Videogame"])
}
