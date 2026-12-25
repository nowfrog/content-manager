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
    /// most recent, but items without a year stay last. Items that are still equal are ordered
    /// by title and then by `id`, so the same items always come out in the same order.
    func sorted(_ items: [CatalogItem], ascending: Bool) -> [CatalogItem] {
        // Each value is read from the model once, not once per comparison.
        items
            .map { item in
                Entry(item: item, title: item.title,
                      year: self == .year ? item.year : ItemYear.none,
                      dateAdded: self == .dateAdded ? item.dateAdded : .distantPast,
                      id: item.id)
            }
            .sorted { precedes($0, $1, ascending: ascending) }
            .map(\.item)
    }

    private struct Entry {
        let item: CatalogItem
        let title: String
        let year: ItemYear
        let dateAdded: Date
        let id: UUID
    }

    private func precedes(_ a: Entry, _ b: Entry, ascending: Bool) -> Bool {
        // Only the title sort follows the direction for titles; as a tiebreak they run A to Z.
        var titlesAscend = true
        switch self {
        case .title:
            titlesAscend = ascending
        case .year:
            let (x, y) = (a.year, b.year)
            if x != y {
                if ascending { return x < y }
                if x == ItemYear.none { return false }
                if y == ItemYear.none { return true }
                return x > y
            }
        case .dateAdded:
            if a.dateAdded != b.dateAdded {
                return ascending ? a.dateAdded < b.dateAdded : a.dateAdded > b.dateAdded
            }
        }
        let order = a.title.localizedStandardCompare(b.title)
        if order != .orderedSame {
            return order == (titlesAscend ? .orderedAscending : .orderedDescending)
        }
        return a.id.uuidString < b.id.uuidString
    }
}
