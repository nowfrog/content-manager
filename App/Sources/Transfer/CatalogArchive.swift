import Foundation
import OSLog

/// The contents of `catalog.json`, the catalog's import and export format.
struct CatalogArchive: Codable, Equatable, Sendable {
    static let formatName = "content-manager-catalog"
    static let currentVersion = 2
    private static let logger = Logger(subsystem: "com.nowfrog.contentmanager", category: "transfer")

    var format: String
    var version: Int
    var exportedAt: Date
    var items: [ArchivedItem]
    var issues: [ArchivedIssue]

    /// Reads a `catalog.json`. Throws `ArchiveError`.
    static func decode(from data: Data) throws -> CatalogArchive {
        // Format and version come first: a newer file may not have the rest in this shape.
        struct Header: Decodable {
            let format: String?
            let version: Int?
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            // Valid JSON that is not an object is someone else's file, not a damaged one.
            guard try JSONSerialization.jsonObject(with: data) is [String: Any] else {
                throw ArchiveError.notAnArchive
            }
            let header = try decoder.decode(Header.self, from: data)
            guard header.format == formatName, let version = header.version, version >= 1 else {
                throw ArchiveError.notAnArchive
            }
            guard version <= currentVersion else { throw ArchiveError.newerVersion }
            return try decoder.decode(CatalogArchive.self, from: data)
        } catch let error as ArchiveError {
            throw error
        } catch {
            // The message shown says nothing of what is wrong with the file.
            logger.error("Could not read catalog.json: \(String(describing: error), privacy: .public)")
            throw ArchiveError.unreadable
        }
    }

    /// The file as `decode` reads it: dates in UTC with whole seconds, pretty-printed, keys sorted.
    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}

extension CatalogArchive {
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        format = try values.decode(String.self, forKey: .format)
        version = try values.decode(Int.self, forKey: .version)
        exportedAt = try values.decode(Date.self, forKey: .exportedAt)
        items = try values.decode([ArchivedItem].self, forKey: .items)
        issues = try values.decodeIfPresent([ArchivedIssue].self, forKey: .issues) ?? []
    }
}

/// An item as written in the file. Nothing is validated here: see `ImportPlan`.
struct ArchivedItem: Codable, Equatable, Sendable {
    struct ExternalIDs: Codable, Equatable, Sendable {
        var tmdb: Int?
        var imdb: String?
        var tvmaze: Int?
        var igdb: Int?
        var isbn: String?
    }

    struct TVProgress: Codable, Equatable, Sendable {
        var nextEpisode: String?
        var allAiredWatched = false
    }

    var id: UUID
    var section: String
    var title: String
    var year: ItemYear
    var status: String
    var notes: String
    var dateAdded: Date
    var cover: String?
    var authors: [String]
    var series: String
    var volume: String
    var language: String
    var directors: [String]
    var actors: [String]
    var platform: String
    var region: String?
    var externalIDs: ExternalIDs
    var tv: TVProgress?
    // The rest is new in version 2.
    /// "yyyy-MM-dd".
    var releaseDate: String?
    var show: ArchivedShow?
    var episodes: [ArchivedEpisode] = []
}

/// What TVmaze says of a show.
struct ArchivedShow: Codable, Equatable, Sendable {
    var status: String?
    var runtime: Int?
    var network: String?
    var tvmazeUpdated: Int?
}

struct ArchivedEpisode: Codable, Equatable, Sendable {
    var tvmazeID: Int?
    var season: Int
    var number: Int
    var title: String
    /// "yyyy-MM-dd".
    var airDate: String?
    var watched: Bool
}

extension ArchivedItem {
    private enum CodingKeys: String, CodingKey {
        case id, section, title, year, status, notes, dateAdded, cover
        case authors, series, volume, language, directors, actors, platform, region
        case externalIDs, tv, releaseDate, show, episodes
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys) throws -> String {
            try values.decodeIfPresent(String.self, forKey: key) ?? ""
        }
        func names(_ key: CodingKeys) throws -> [String] {
            try values.decodeIfPresent([String].self, forKey: key) ?? []
        }
        id = try values.decode(UUID.self, forKey: .id)
        section = try values.decode(String.self, forKey: .section)
        title = try values.decode(String.self, forKey: .title)
        status = try values.decode(String.self, forKey: .status)
        dateAdded = try values.decode(Date.self, forKey: .dateAdded)
        year = try Self.year(in: values)
        notes = try text(.notes)
        cover = try values.decodeIfPresent(String.self, forKey: .cover)
        authors = try names(.authors)
        series = try text(.series)
        volume = try text(.volume)
        language = try text(.language)
        directors = try names(.directors)
        actors = try names(.actors)
        platform = try text(.platform)
        region = try values.decodeIfPresent(String.self, forKey: .region)
        externalIDs = try values.decodeIfPresent(ExternalIDs.self, forKey: .externalIDs) ?? ExternalIDs()
        tv = try values.decodeIfPresent(TVProgress.self, forKey: .tv)
        releaseDate = try values.decodeIfPresent(String.self, forKey: .releaseDate)
        show = try values.decodeIfPresent(ArchivedShow.self, forKey: .show)
        episodes = try values.decodeIfPresent([ArchivedEpisode].self, forKey: .episodes) ?? []
    }

    /// A number, the string "TBA", or null.
    private static func year(in values: KeyedDecodingContainer<CodingKeys>) throws -> ItemYear {
        guard values.contains(.year), try !values.decodeNil(forKey: .year) else { return ItemYear.none }
        if let number = try? values.decode(Int.self, forKey: .year) { return .year(number) }
        guard try values.decode(String.self, forKey: .year) == "TBA" else {
            throw DecodingError.dataCorruptedError(forKey: .year, in: values,
                                                   debugDescription: "Not a year")
        }
        return .tba
    }

    func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(section, forKey: .section)
        try values.encode(title, forKey: .title)
        switch year {
        case .none: try values.encodeNil(forKey: .year)
        case .year(let number): try values.encode(number, forKey: .year)
        case .tba: try values.encode("TBA", forKey: .year)
        }
        try values.encode(status, forKey: .status)
        try values.encode(notes, forKey: .notes)
        try values.encode(dateAdded, forKey: .dateAdded)
        try values.encode(cover, forKey: .cover)
        try values.encode(authors, forKey: .authors)
        try values.encode(series, forKey: .series)
        try values.encode(volume, forKey: .volume)
        try values.encode(language, forKey: .language)
        try values.encode(directors, forKey: .directors)
        try values.encode(actors, forKey: .actors)
        try values.encode(platform, forKey: .platform)
        try values.encode(region, forKey: .region)
        try values.encode(externalIDs, forKey: .externalIDs)
        try values.encodeIfPresent(tv, forKey: .tv)
        try values.encodeIfPresent(releaseDate, forKey: .releaseDate)
        try values.encodeIfPresent(show, forKey: .show)
        try values.encode(episodes, forKey: .episodes)
    }
}

extension ArchivedItem.TVProgress {
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        nextEpisode = try values.decodeIfPresent(String.self, forKey: .nextEpisode)
        allAiredWatched = try values.decodeIfPresent(Bool.self, forKey: .allAiredWatched) ?? false
    }
}

struct ArchivedIssue: Codable, Equatable, Sendable {
    var kind: String
    var title: String
    var detail: String
    /// The item the issue is about, if known.
    var itemID: UUID?
}

enum ArchiveError: LocalizedError {
    case notAnArchive
    case newerVersion
    case unreadable

    var errorDescription: String? {
        switch self {
        case .notAnArchive: "This isn't a Content Manager export."
        case .newerVersion: "This file was made by a newer version of Content Manager."
        case .unreadable: "Couldn't read this file."
        }
    }
}
