import Foundation

/// Stub: the editor's form values.
struct ItemDraft: Equatable {
    var title = "", yearText = "", notes = "", series = "", volume = "", language = "", platform = ""
    var authors: [String] = [], directors: [String] = [], actors: [String] = []
    var status: ItemStatus
    var region: GameRegion?
    var pendingCoverData: Data?
    var removeCover = false

    init(section: CatalogSection) { status = section.statuses[0] }
    init(item: CatalogItem) { status = item.status }

    var validationMessage: String? { nil }

    @MainActor func apply(to item: CatalogItem, coverStore: CoverStore) async throws {}

    @MainActor func makeItem(section: CatalogSection, coverStore: CoverStore) async throws -> CatalogItem {
        CatalogItem(section: section, title: "")
    }
}
