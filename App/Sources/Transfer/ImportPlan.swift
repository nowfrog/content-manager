import Foundation

/// What an import will add: the file's items validated and normalized, and the problems found.
struct ImportPlan: Sendable {
    /// An item ready to become a `CatalogItem`.
    struct PlannedItem: Sendable, Equatable {
        var id: UUID
        var section: CatalogSection
        var title: String
        var year: ItemYear
        var status: ItemStatus
        var notes: String
        var dateAdded: Date
        /// The cover's entry in the archive, to be read with `ArchiveReader.coverData(at:)`.
        var coverPath: String?
        var authors: [String]
        var series: String
        var volume: String
        var language: String
        var directors: [String]
        var actors: [String]
        var platform: String
        var region: GameRegion?
        var tmdbID: Int?
        var imdbID: String?
        var tvmazeID: Int?
        var igdbID: Int?
        var isbn: String?
        var tvNextEpisode: String?
        var tvAllAiredWatched: Bool
        var releaseDay: ReleaseDay?
        var show: ArchivedShow?
        var episodes: [PlannedEpisode]
    }

    /// An episode ready to become a `TVEpisode`.
    struct PlannedEpisode: Sendable, Equatable {
        var tvmazeID: Int?
        var season: Int
        var number: Int
        var title: String
        var airDate: ReleaseDay?
        var watched: Bool
    }

    var items: [PlannedItem]
    /// The issues recorded in the file, followed by those found while planning.
    var issues: [ArchivedIssue]

    static func make(from archive: CatalogArchive) -> ImportPlan {
        var plan = ImportPlan(items: [], issues: archive.issues)
        var ids: Set<UUID> = []
        let currentYear = Calendar(identifier: .gregorian).component(.year, from: .now)

        for archived in archive.items {
            let title = ItemDraft.normalized(archived.title)
            /// `itemID` is nil for an item that is skipped.
            func report(_ detail: String, itemID: UUID? = nil) {
                plan.issues.append(ArchivedIssue(kind: "import", title: title, detail: detail, itemID: itemID))
            }

            guard !title.isEmpty else {
                report("Skipped an item with no title")
                continue
            }
            guard let section = CatalogSection(rawValue: archived.section) else {
                report("Skipped '\(title)': unknown section '\(archived.section)'.")
                continue
            }
            guard ids.insert(archived.id).inserted else {
                report("Skipped '\(title)': another item in the file has the same id.")
                continue
            }

            var year = archived.year
            // The editor's rule for what a year is.
            if ItemYear.parse(year.displayText) == nil {
                report("Invalid year for '\(title)' — left empty.", itemID: archived.id)
                year = ItemYear.none
            }

            let status: ItemStatus
            if let known = ItemStatus(rawValue: archived.status), section.statuses.contains(known) {
                status = known
            } else {
                status = section.defaultStatus(for: year, currentYear: currentYear)
                report("Unknown status '\(archived.status)' for '\(title)' — set to \(status.title).",
                       itemID: archived.id)
            }

            var region: GameRegion?
            if section == .videogames, let raw = archived.region {
                region = GameRegion(rawValue: raw)
                if region == nil {
                    report("Unknown region '\(raw)' for '\(title)' — left empty.", itemID: archived.id)
                }
            }

            var coverPath = archived.cover
            if let path = coverPath, !isCover(path, of: archived.id) {
                report("Couldn't use the cover of '\(title)'.", itemID: archived.id)
                coverPath = nil
            }

            let releaseDay = archived.releaseDate.flatMap(ReleaseDay.init(iso:))
            if archived.releaseDate != nil, releaseDay == nil {
                report("Invalid release date for '\(title)' — left empty.", itemID: archived.id)
            }

            plan.items.append(PlannedItem(
                id: archived.id,
                section: section,
                title: title,
                year: year,
                status: status,
                notes: archived.notes.trimmingCharacters(in: .whitespacesAndNewlines),
                dateAdded: archived.dateAdded,
                coverPath: coverPath,
                authors: ItemDraft.normalized(archived.authors),
                series: ItemDraft.normalized(archived.series),
                volume: ItemDraft.normalized(archived.volume),
                language: ItemDraft.normalized(archived.language),
                directors: ItemDraft.normalized(archived.directors),
                actors: ItemDraft.normalized(archived.actors),
                platform: ItemDraft.normalized(archived.platform),
                region: region,
                tmdbID: archived.externalIDs.tmdb,
                imdbID: optionalText(archived.externalIDs.imdb),
                tvmazeID: archived.externalIDs.tvmaze,
                igdbID: archived.externalIDs.igdb,
                isbn: optionalText(archived.externalIDs.isbn),
                tvNextEpisode: optionalText(archived.tv?.nextEpisode),
                tvAllAiredWatched: archived.tv?.allAiredWatched ?? false,
                releaseDay: releaseDay,
                show: archived.show,
                episodes: section == .tvShows ? episodes(archived.episodes) : []))
        }
        return plan
    }

    /// Of two episodes with the same season and number, the first is kept.
    private static func episodes(_ archived: [ArchivedEpisode]) -> [PlannedEpisode] {
        var codes: Set<EpisodeCode> = []
        return archived.compactMap { episode in
            guard codes.insert(EpisodeCode(season: episode.season, number: episode.number)).inserted else {
                return nil
            }
            return PlannedEpisode(tvmazeID: episode.tvmazeID, season: episode.season, number: episode.number,
                                  title: ItemDraft.normalized(episode.title),
                                  airDate: episode.airDate.flatMap(ReleaseDay.init(iso:)),
                                  watched: episode.watched)
        }
    }

    /// Whether the path is exactly `covers/<id>.<ext>`, so it names nothing but this item's cover.
    static func isCover(_ path: String, of id: UUID) -> Bool {
        guard let match = path.wholeMatch(of: /covers\/([0-9A-Fa-f-]{36})\.[0-9A-Za-z]+/) else { return false }
        return UUID(uuidString: String(match.1)) == id
    }

    private static func optionalText(_ text: String?) -> String? {
        let normalized = ItemDraft.normalized(text ?? "")
        return normalized.isEmpty ? nil : normalized
    }
}
