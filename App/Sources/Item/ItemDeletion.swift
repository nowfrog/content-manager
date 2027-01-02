import SwiftData

extension CatalogItem {
    /// Deletes the item and the issues about it and saves, then deletes its cover files. If the
    /// save fails the item, its issues and its files stay. Does nothing if the item is already gone.
    @MainActor
    func removeFromCatalog(coverStore: CoverStore) throws {
        guard let context = modelContext, !isDeleted else { return }
        let cover = coverFileName
        for issue in try context.fetch(FetchDescriptor<CatalogIssue>()) where issue.concerns(self) {
            context.delete(issue)
        }
        context.delete(self)
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        if let cover { ItemDraft.deleteCover(cover, in: coverStore) }
    }
}
