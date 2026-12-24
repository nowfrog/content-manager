import Foundation

/// How a section's items are ordered.
enum CatalogSort: String, CaseIterable {
    case title, year, dateAdded

    var title: String {
        switch self {
        case .title: "Title"
        case .year: "Year"
        case .dateAdded: "Date Added"
        }
    }

    /// Items in order. Titles compare as Finder does (case- and accent-insensitive).
    /// Year follows `ItemYear` (years, then TBA, then none); descending puts TBA first as the
    /// most recent, but items without a year stay last. Equal years are ordered by title.
    func sorted(_ items: [CatalogItem], ascending: Bool) -> [CatalogItem] {
        items.sorted { a, b in
            switch self {
            case .title:
                return Self.compareTitles(a, b) == (ascending ? .orderedAscending : .orderedDescending)
            case .year:
                let (x, y) = (a.year, b.year)
                if x == y { return Self.compareTitles(a, b) == .orderedAscending }
                if ascending { return x < y }
                if x == ItemYear.none { return false }
                if y == ItemYear.none { return true }
                return x > y
            case .dateAdded:
                return ascending ? a.dateAdded < b.dateAdded : a.dateAdded > b.dateAdded
            }
        }
    }

    private static func compareTitles(_ a: CatalogItem, _ b: CatalogItem) -> ComparisonResult {
        a.title.localizedStandardCompare(b.title)
    }
}
