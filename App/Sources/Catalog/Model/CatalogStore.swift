import Foundation
import SwiftData

enum CatalogStore {
    static let storeName = "ContentManager"

    /// Creates the catalog container. Persistent by default (Application Support);
    /// `url` overrides the store location (used by tests). Throws on failure.
    static func makeContainer(inMemory: Bool, url: URL? = nil) throws -> ModelContainer {
        let schema = Schema(versionedSchema: CatalogSchemaV1.self)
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
}
