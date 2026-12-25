import Foundation
import SwiftData

extension CatalogSchemaV2 {
    /// A problem to show to the user, such as something an import could not bring in as it was.
    @Model
    final class CatalogIssue {
        @Attribute(.unique) var id: UUID = UUID()
        /// "import", "export" or "unmatched".
        var kind: String = ""
        var title: String = ""
        var detail: String = ""
        var createdAt: Date = Date.now

        init(kind: String, title: String, detail: String) {
            self.id = UUID()
            self.kind = kind
            self.title = title
            self.detail = detail
            self.createdAt = Date.now
        }
    }
}

typealias CatalogIssue = CatalogSchemaV2.CatalogIssue
