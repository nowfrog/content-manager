import Foundation
import OSLog
import SwiftData

enum CatalogStore {
    static let storeName = "ContentManager"

    /// Creates the catalog container. Persistent by default (Application Support);
    /// `url` overrides the store location (used by tests). Throws on failure.
    static func makeContainer(inMemory: Bool, url: URL? = nil) throws -> ModelContainer {
        let schema = Schema(versionedSchema: CatalogSchemaV2.self)
        let config: ModelConfiguration
        if inMemory {
            config = ModelConfiguration(storeName, schema: schema, isStoredInMemoryOnly: true)
        } else if let url {
            config = ModelConfiguration(storeName, schema: schema, url: url, cloudKitDatabase: .none)
        } else {
            config = ModelConfiguration(storeName, schema: schema, isStoredInMemoryOnly: false, cloudKitDatabase: .none)
        }
        return try ModelContainer(for: schema, migrationPlan: CatalogMigrationPlan.self, configurations: [config])
    }

    #if DEBUG
    /// Deletes the persistent catalog and its covers. Only for UI tests, before the store is opened.
    static func deletePersistentStore() {
        let store = ModelConfiguration(storeName, schema: Schema(versionedSchema: CatalogSchemaV2.self),
                                       isStoredInMemoryOnly: false, cloudKitDatabase: .none).url
        for suffix in ["", "-wal", "-shm"] {
            try? FileManager.default.removeItem(at: URL(fileURLWithPath: store.path + suffix))
        }
        try? FileManager.default.removeItem(at: URL.applicationSupportDirectory.appendingPathComponent("Covers"))
    }
    #endif
}

extension CatalogStore {
    /// Deletes the covers that no item uses: an import that was interrupted leaves the ones it
    /// had stored. Only for when nothing is storing covers, as at launch. If the items cannot
    /// be read, nothing is deleted.
    @MainActor
    static func deleteUnusedCovers(context: ModelContext, coverStore: CoverStore) {
        do {
            let items = try context.fetch(FetchDescriptor<CatalogItem>())
            try coverStore.deleteAll(except: Set(items.compactMap(\.coverFileName)))
        } catch {
            Logger(subsystem: "com.nowfrog.contentmanager", category: "covers")
                .error("Could not delete unused covers: \(String(describing: error), privacy: .public)")
        }
    }
}
