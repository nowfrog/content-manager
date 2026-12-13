import Foundation
import SwiftData

enum CatalogSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] { [CatalogItem.self] }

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

        init(section: CatalogSection, title: String) {
            self.id = UUID()
            self.sectionRaw = section.rawValue
            self.title = title
            self.statusRaw = (section.statuses.first ?? .unread).rawValue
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
            get { ItemStatus(rawValue: statusRaw) ?? .unread }
            set { statusRaw = newValue.rawValue }
        }

        var region: GameRegion? {
            get { regionRaw.flatMap(GameRegion.init(rawValue:)) }
            set { regionRaw = newValue?.rawValue }
        }
    }
}

typealias CatalogItem = CatalogSchemaV1.CatalogItem

enum CatalogMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [CatalogSchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}
