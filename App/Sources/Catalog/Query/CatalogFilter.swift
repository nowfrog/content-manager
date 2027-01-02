import Foundation

/// A property a section's items can be filtered by.
enum FilterDimension: Hashable {
    case status, year, field(ManualField)

    static func all(for section: CatalogSection) -> [FilterDimension] {
        [.status, .year] + section.manualFields.map { .field($0) }
    }

    var title: String {
        switch self {
        case .status: "Status"
        case .year: "Year"
        case .field(let field): field.title
        }
    }

    /// Stable name used in accessibility identifiers.
    var id: String {
        switch self {
        case .status: "status"
        case .year: "year"
        case .field(let field): field.rawValue
        }
    }
}

extension CatalogSection {
    /// The filters offered on the section's page, in order.
    var browseDimensions: [FilterDimension] {
        switch self {
        case .books, .comics, .mangas: [.field(.series), .field(.authors), .field(.language), .year]
        case .movies, .tvShows: [.field(.directors), .field(.actors), .year]
        case .videogames: [.field(.platform), .field(.region), .year]
        }
    }

    /// The sections those filters count and show together: Movies and TV Shows share theirs.
    var browseSections: [CatalogSection] {
        switch self {
        case .movies, .tvShows: [.movies, .tvShows]
        case .books, .comics, .mangas, .videogames: [self]
        }
    }

    /// The name of a filter on the section's page.
    func browseTitle(for dimension: FilterDimension) -> String {
        switch dimension {
        case .year:
            switch self {
            case .books, .comics, .mangas: "Date Published"
            case .movies, .tvShows, .videogames: "Release Date"
            }
        case .field(.authors): "Author"
        case .status, .field: dimension.title
        }
    }
}

/// One value of a dimension and the number of items that have it.
struct FilterValue: Hashable {
    /// Normalized form, shared by every spelling of the value. Empty for "Unassigned".
    let key: String
    let display: String
    let count: Int

    /// The status a value of the status dimension stands for, nil in any other dimension.
    func status(in dimension: FilterDimension) -> ItemStatus? {
        dimension == .status ? ItemStatus(rawValue: key) : nil
    }
}

/// The values picked per dimension. An item must match all of them.
struct CatalogFilter: Equatable {
    static let unassigned = "Unassigned"

    /// A picked value: its normalized key, and the text it was picked as, which stays
    /// readable after the last item with it is edited away.
    struct Selection: Hashable {
        let key: String
        let display: String
    }

    var selections: [FilterDimension: Selection] = [:]

    mutating func select(_ value: FilterValue, for dimension: FilterDimension) {
        selections[dimension] = Selection(key: value.key, display: value.display)
    }

    /// Matching items, in the order given.
    func apply(_ items: [CatalogItem]) -> [CatalogItem] {
        guard !selections.isEmpty else { return items }
        return items.filter { item in
            selections.allSatisfy { dimension, selection in
                Self.entries(of: item, for: dimension).contains { $0.key == selection.key }
            }
        }
    }

    /// The distinct values among `items`, each shown with its first-seen spelling.
    /// "Unassigned" comes first; then statuses in section order, years newest first
    /// followed by TBA, and everything else alphabetically.
    static func values(for dimension: FilterDimension, in items: [CatalogItem]) -> [FilterValue] {
        var displays: [String: String] = [:]
        var counts: [String: Int] = [:]
        for item in items {
            var counted: Set<String> = []
            for entry in entries(of: item, for: dimension) where counted.insert(entry.key).inserted {
                if displays[entry.key] == nil { displays[entry.key] = entry.display }
                counts[entry.key, default: 0] += 1
            }
        }
        return displays
            .map { FilterValue(key: $0.key, display: $0.value, count: counts[$0.key] ?? 0) }
            .sorted { precedes($0, $1, in: dimension) }
    }

    private static func precedes(_ a: FilterValue, _ b: FilterValue, in dimension: FilterDimension) -> Bool {
        if a.key.isEmpty || b.key.isEmpty { return a.key.isEmpty && !b.key.isEmpty }
        switch dimension {
        case .status:
            // Every section lists its statuses in the order `ItemStatus` declares them.
            return statusRank(a.key) < statusRank(b.key)
        case .year:
            // TBA is not a number, so it ranks after every year.
            return (Int(a.key) ?? Int.min) > (Int(b.key) ?? Int.min)
        case .field:
            return a.display.localizedStandardCompare(b.display) == .orderedAscending
        }
    }

    private static func statusRank(_ key: String) -> Int {
        ItemStatus.allCases.firstIndex { $0.rawValue == key } ?? ItemStatus.allCases.count
    }

    /// The form shared by every spelling of a value.
    static func key(of value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// An item's values for a dimension: never empty, "Unassigned" when it has none.
    private static func entries(of item: CatalogItem, for dimension: FilterDimension) -> [(key: String, display: String)] {
        let raw: [String]
        switch dimension {
        case .status:
            return [(item.status.rawValue, item.status.title)]
        case .year:
            raw = [item.year.displayText]
        case .field(let field):
            switch field {
            case .authors: raw = item.authors
            case .series: raw = [item.series]
            case .volume: raw = [item.volume]
            case .language: raw = [item.language]
            case .directors: raw = item.directors
            case .actors: raw = item.actors
            case .platform: raw = [item.platform]
            case .region: raw = [item.region?.title ?? ""]
            }
        }
        let found = raw.compactMap { value -> (key: String, display: String)? in
            let display = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !display.isEmpty else { return nil }
            // A platform's long and short spellings are one value, shown by its code.
            if dimension == .field(.platform), let platform = GamePlatform.resolve(display) {
                return (platform.rawValue, platform.code)
            }
            return (key(of: display), display)
        }
        return found.isEmpty ? [("", unassigned)] : found
    }
}
