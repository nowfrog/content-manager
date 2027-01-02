import Foundation
import SwiftData

/// Deletes whole sections of the catalog, for Settings › Delete Content.
@MainActor
enum CatalogWiper {
    /// Deletes the items of `sections`, their episodes and the issues about them, and saves, then
    /// deletes their cover files. If the save fails nothing is deleted. Returns how many items went.
    static func delete(sections: Set<CatalogSection>, context: ModelContext, coverStore: CoverStore,
                       save: (ModelContext) throws -> Void = { try $0.save() }) throws -> Int {
        let raws = sections.map(\.rawValue)
        let items = try context.fetch(FetchDescriptor<CatalogItem>(
            predicate: #Predicate { raws.contains($0.sectionRaw) }))
        let issues = try context.fetch(FetchDescriptor<CatalogIssue>())
        let covers = items.compactMap(\.coverFileName)
        // Matched before anything is deleted: an issue is compared with the items' fields.
        for issue in issues where items.contains(where: issue.concerns) { context.delete(issue) }
        // Their episodes cascade.
        for item in items { context.delete(item) }
        do {
            try save(context)
        } catch {
            context.rollback()
            throw error
        }
        for cover in covers { ItemDraft.deleteCover(cover, in: coverStore) }
        return items.count
    }
}
