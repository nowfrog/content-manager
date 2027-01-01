import Foundation

extension CatalogIssue {
    /// Whether the issue is about `item`: linked to it, or, when linked to nothing (as every issue
    /// before 0.4 is), titled as it is, ignoring case and diacritics.
    func concerns(_ item: CatalogItem) -> Bool {
        if let itemID { return itemID == item.id }
        return Self.folded(title) == Self.folded(item.title)
    }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
