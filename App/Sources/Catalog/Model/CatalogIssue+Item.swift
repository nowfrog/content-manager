import Foundation
import SwiftData

extension CatalogIssue {
    /// Whether the issue is about `item`: linked to it, or, when linked to nothing (as every issue
    /// before 0.4 is), titled as it is, ignoring case and diacritics.
    func concerns(_ item: CatalogItem) -> Bool {
        if let itemID { return itemID == item.id }
        return Self.folded(title) == Self.folded(item.title)
    }

    /// The issues to delete together with `deleted`: those about one of them. An issue that goes by
    /// its title alone stays while an item that is not being deleted has that title too.
    /// To be called before the items are deleted.
    static func leaving(with deleted: [CatalogItem], in context: ModelContext) throws -> [CatalogIssue] {
        let about = try context.fetch(FetchDescriptor<CatalogIssue>())
            .filter { issue in deleted.contains(where: issue.concerns) }
        guard about.contains(where: { $0.itemID == nil }) else { return about }
        let ids = Set(deleted.map(\.id))
        let survivors = try context.fetch(FetchDescriptor<CatalogItem>()).filter { !ids.contains($0.id) }
        return about.filter { $0.itemID != nil || !survivors.contains(where: $0.concerns) }
    }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
