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
        // Matched before anything is deleted: an issue is compared with the items' fields.
        let issues = try CatalogIssue.leaving(with: items, in: context)
        let covers = items.compactMap(\.coverFileName)
        for issue in issues { context.delete(issue) }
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
