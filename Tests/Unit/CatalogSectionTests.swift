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
        #expect(UIImage(systemName: s.tileSymbol) != nil, "missing tile symbol \(s.tileSymbol)")
        #expect(UIImage(systemName: s.tileBadgeSymbol) != nil, "missing badge symbol \(s.tileBadgeSymbol)")
    }
}
