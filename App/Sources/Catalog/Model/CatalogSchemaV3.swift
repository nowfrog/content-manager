import Foundation
import SwiftData

/// The catalog of version 0.4: V2 plus release days, TV details, episodes and issues linked to items.
/// Every addition is optional, has a default or is a new model, so V2 migrates to it lightweight.
enum CatalogSchemaV3: VersionedSchema {
    static let versionIdentifier = Schema.Version(3, 0, 0)
    static var models: [any PersistentModel.Type] { [CatalogItem.self, CatalogIssue.self, TVEpisode.self] }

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
        /// The full release day, as "yyyy-MM-dd"; see `releaseDay`.
        var releaseDateISO: String?
        /// TVmaze's status of the show, such as "Running" or "Ended".
        var tvShowStatus: String?
        /// Minutes per episode.
        var tvRuntime: Int?
        var tvNetwork: String?
        /// TVmaze's `updated` stamp of the show when its episodes were last fetched.
        var tvmazeUpdated: Int?
        /// When the release day was last checked online.
        var releaseCheckedAt: Date?
        @Relationship(deleteRule: .cascade, inverse: \TVEpisode.show) var episodes: [TVEpisode] = []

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

        /// The full release day; nil when there is none or it is not a valid day.
        var releaseDay: ReleaseDay? {
            get { releaseDateISO.flatMap(ReleaseDay.init(iso:)) }
            set { releaseDateISO = newValue?.iso }
        }
    }

    /// A problem to show to the user, such as something an import could not bring in as it was.
    @Model
    final class CatalogIssue {
        @Attribute(.unique) var id: UUID = UUID()
        /// "import", "export", "unmatched" or "online".
        var kind: String = ""
        var title: String = ""
        var detail: String = ""
        var createdAt: Date = Date.now
        /// The item the issue is about, if known; see `concerns(_:)`.
        var itemID: UUID?

        init(kind: String, title: String, detail: String, itemID: UUID? = nil) {
            self.id = UUID()
            self.kind = kind
            self.title = title
            self.detail = detail
            self.createdAt = Date.now
            self.itemID = itemID
        }
    }

    /// An episode of a TV show.
    @Model
    final class TVEpisode {
        @Attribute(.unique) var id: UUID = UUID()
        var tvmazeID: Int?
        var season: Int = 0
        var number: Int = 0
        var title: String = ""
        /// The day it airs, as "yyyy-MM-dd"; nil while unknown.
        var airDateISO: String?
        var watched: Bool = false
        var show: CatalogItem?

        init(season: Int, number: Int, title: String, airDateISO: String? = nil, watched: Bool = false,
             tvmazeID: Int? = nil) {
            self.id = UUID()
            self.season = season
            self.number = number
            self.title = title
            self.airDateISO = airDateISO
            self.watched = watched
            self.tvmazeID = tvmazeID
        }

        var airDay: ReleaseDay? {
            airDateISO.flatMap(ReleaseDay.init(iso:))
        }

        var code: EpisodeCode {
            EpisodeCode(season: season, number: number)
        }
    }
}

typealias CatalogItem = CatalogSchemaV3.CatalogItem
typealias CatalogIssue = CatalogSchemaV3.CatalogIssue
typealias TVEpisode = CatalogSchemaV3.TVEpisode
