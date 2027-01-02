import Foundation

/// How the items of a grid group are ordered.
enum CatalogSort {
    /// Items by title, as Finder compares them (case- and accent-insensitive). Items with the
    /// same title are ordered by `id`, so the same items always come out in the same order.
    static func byTitle(_ items: [CatalogItem]) -> [CatalogItem] {
        // Each title is read from the model once, not once per comparison.
        items
            .map { (item: $0, title: $0.title, id: $0.id.uuidString) }
            .sorted { a, b in
                let order = a.title.localizedStandardCompare(b.title)
                return order == .orderedSame ? a.id < b.id : order == .orderedAscending
            }
            .map { $0.item }
    }
}
