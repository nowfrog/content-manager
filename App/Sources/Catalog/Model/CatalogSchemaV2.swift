import Foundation
import SwiftData

/// The catalog as version 0.3 stored it. Frozen: it is the source of the migration to V3.
enum CatalogSchemaV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)
    static var models: [any PersistentModel.Type] { [CatalogItem.self, CatalogIssue.self] }

    @Model
    final class CatalogItem {
        @Attribute(.unique) var id: UUID = UUID()
        var sectionRaw: String = CatalogSection.books.rawValue
        var title: String = ""
        var yearValue: Int?
        var yearIsTBA: Bool = false
        var statusRaw: String = ItemStatus.unread.rawValue
        var notes: String = ""
        var dateAdded: Date = Date.now
        var coverFileName: String?
        var authors: [String] = []
        var series: String = ""
        var volume: String = ""
        var language: String = ""
        var directors: [String] = []
        var actors: [String] = []
        var platform: String = ""
        var regionRaw: String?
        var tmdbID: Int?
        var imdbID: String?
        var tvmazeID: Int?
        var igdbID: Int?
        var isbn: String?
        /// The next episode to watch, as "S01E18".
        var tvNextEpisode: String?
        var tvAllAiredWatched: Bool = false

        init(section: CatalogSection, title: String) {
            self.id = UUID()
            self.sectionRaw = section.rawValue
            self.title = title
            // No year yet, so the section's default for none.
            self.statusRaw = section.defaultStatus(
                for: ItemYear.none,
                currentYear: Calendar(identifier: .gregorian).component(.year, from: .now)).rawValue
            self.dateAdded = Date.now
        }

        var section: CatalogSection {
            get { CatalogSection(rawValue: sectionRaw) ?? .books }
            set { sectionRaw = newValue.rawValue }
        }

        var year: ItemYear {
            get {
                if yearIsTBA { return .tba }
                if let yearValue { return .year(yearValue) }
                return ItemYear.none
            }
            set {
                switch newValue {
                case .none: yearValue = nil; yearIsTBA = false
                case .year(let y): yearValue = y; yearIsTBA = false
                case .tba: yearValue = nil; yearIsTBA = true
                }
            }
        }

        var status: ItemStatus {
            // A raw value this version does not know reads as the section's released status.
            get { ItemStatus(rawValue: statusRaw) ?? section.releasedStatus }
            set { statusRaw = newValue.rawValue }
        }

        var region: GameRegion? {
            get { regionRaw.flatMap(GameRegion.init(rawValue:)) }
            set { regionRaw = newValue?.rawValue }
        }
    }
}

enum CatalogMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [CatalogSchemaV1.self, CatalogSchemaV2.self, CatalogSchemaV3.self]
    }
    static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: CatalogSchemaV1.self, toVersion: CatalogSchemaV2.self),
            .lightweight(fromVersion: CatalogSchemaV2.self, toVersion: CatalogSchemaV3.self),
        ]
    }
}
