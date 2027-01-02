import Foundation

/// Renames or removes one value of a dimension in every item that has it. The caller saves.
@MainActor
enum CatalogValueEditor {
    /// Only the names people type can be changed as a whole.
    static func isEditable(_ d: FilterDimension) -> Bool {
        switch d {
        case .field(.authors), .field(.series), .field(.directors), .field(.actors): true
        case .status, .year, .field: false
        }
    }

    /// Gives the value with `key` a new name, merging it with the value of that name if there
    /// is one. Returns the number of items changed.
    static func rename(key: String, to name: String, dimension: FilterDimension, in items: [CatalogItem]) -> Int {
        let name = ItemDraft.normalized(name)
        guard !key.isEmpty, !name.isEmpty else { return 0 }
        let keys: Set<String> = [key, CatalogFilter.key(of: name)]
        return rewrite(dimension, in: items) { entries in
            guard entries.contains(where: { keys.contains(CatalogFilter.key(of: $0)) }) else { return entries }
            var seen: Set<String> = []
            return entries
                .map { keys.contains(CatalogFilter.key(of: $0)) ? name : $0 }
                .filter { seen.insert(CatalogFilter.key(of: $0)).inserted }
        }
    }

    /// Takes the value with `key` off every item; the items stay. Returns the number of items changed.
    static func remove(key: String, dimension: FilterDimension, in items: [CatalogItem]) -> Int {
        guard !key.isEmpty else { return 0 }
        return rewrite(dimension, in: items) { entries in
            entries.filter { CatalogFilter.key(of: $0) != key }
        }
    }

    /// Writes back the entries of the items for which `change` gives different ones.
    private static func rewrite(_ dimension: FilterDimension, in items: [CatalogItem],
                                _ change: ([String]) -> [String]) -> Int {
        guard isEditable(dimension), case .field(let field) = dimension else { return 0 }
        var changed = 0
        for item in items {
            let old: [String] = switch field {
            case .authors: item.authors
            case .directors: item.directors
            case .actors: item.actors
            default: item.series.isEmpty ? [] : [item.series]
            }
            let new = change(old)
            guard new != old else { continue }
            changed += 1
            switch field {
            case .authors: item.authors = new
            case .directors: item.directors = new
            case .actors: item.actors = new
            default: item.series = new.first ?? ""
            }
        }
        return changed
    }
}

extension FilterDimension {
    /// The name of one value of the dimension.
    var singularTitle: String {
        switch self {
        case .field(.authors): "Author"
        case .field(.directors): "Director"
        case .field(.actors): "Actor"
        case .status, .year, .field: title
        }
    }
}
