import Foundation
import OSLog
import SwiftData
import ZIPFoundation

/// Writes the whole catalog and its covers to a zip that `CatalogImporter` reads back.
@MainActor
struct CatalogExporter {
    /// Where Settings puts the exports: the app's folder, which Files shows.
    static var exportsDirectory: URL {
        URL.documentsDirectory.appendingPathComponent("Exports", isDirectory: true)
    }

    private static let issueKind = "export"

    /// Called for each item whose cover could not be read and so is not in the file.
    var onMissingCover: (_ title: String) -> Void = { _ in }

    /// Writes `ContentManager-<yyyy-MM-dd>.zip` in `directory`, taking the place of one of the same
    /// day, and returns where it is. A cover that cannot be read is left out and becomes an issue.
    /// `context` should be one of its own: the issues are saved with it.
    func export(context: ModelContext, coverStore: CoverStore, to directory: URL) async throws -> URL {
        let items = try context.fetch(FetchDescriptor<CatalogItem>(
            sortBy: [SortDescriptor(\.dateAdded), SortDescriptor(\.title)]))
        var sources: [Source] = []
        var lastSecond = -Double.infinity
        for item in items {
            var archived = Self.archived(item)
            // The file holds whole seconds: each item gets a later one than the item before,
            // so that the order survives the import.
            lastSecond = max(item.dateAdded.timeIntervalSince1970.rounded(.down), lastSecond + 1)
            archived.dateAdded = Date(timeIntervalSince1970: lastSecond)
            sources.append(Source(item: archived, coverFile: item.coverFileName.flatMap {
                coverStore.url(for: $0, thumbnail: false)
            }, hasCover: item.coverFileName != nil))
        }

        // Reading the covers and zipping them are slow: they run off the main actor.
        let toWrite = sources
        let (url, missing) = try await Task.detached(priority: .userInitiated) {
            try Self.write(toWrite, in: directory)
        }.value

        record(missing, in: context)
        missing.forEach(onMissingCover)
        return url
    }

    /// An item to write, and the file its cover is read from.
    private struct Source: Sendable {
        var item: ArchivedItem
        var coverFile: URL?
        var hasCover: Bool
    }

    private static func archived(_ item: CatalogItem) -> ArchivedItem {
        let hasTV = item.section == .tvShows || item.tvNextEpisode != nil || item.tvAllAiredWatched
        let show = ArchivedShow(status: item.tvShowStatus, runtime: item.tvRuntime, network: item.tvNetwork,
                                tvmazeUpdated: item.tvmazeUpdated)
        let episodes = item.episodes.sorted { $0.code < $1.code }.map {
            ArchivedEpisode(tvmazeID: $0.tvmazeID, season: $0.season, number: $0.number, title: $0.title,
                            airDate: $0.airDateISO, watched: $0.watched)
        }
        return ArchivedItem(
            id: item.id, section: item.sectionRaw, title: item.title, year: item.year, status: item.statusRaw,
            notes: item.notes, dateAdded: item.dateAdded, cover: nil, authors: item.authors, series: item.series,
            volume: item.volume, language: item.language, directors: item.directors, actors: item.actors,
            platform: item.platform, region: item.regionRaw,
            externalIDs: ArchivedItem.ExternalIDs(tmdb: item.tmdbID, imdb: item.imdbID, tvmaze: item.tvmazeID,
                                                  igdb: item.igdbID, isbn: item.isbn),
            tv: hasTV ? ArchivedItem.TVProgress(nextEpisode: item.tvNextEpisode,
                                                allAiredWatched: item.tvAllAiredWatched) : nil,
            releaseDate: item.releaseDay?.iso,
            show: show == ArchivedShow() ? nil : show,
            episodes: episodes)
    }

    /// Returns the zip and the titles of the items whose cover is not in it.
    private nonisolated static func write(_ sources: [Source],
                                          in directory: URL) throws -> (url: URL, missing: [String]) {
        let files = FileManager.default
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        // Built aside, so that a failure leaves no half file and keeps an earlier export.
        let partial = files.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).zip")
        // Already moved away when the export succeeds.
        defer { try? files.removeItem(at: partial) }
        let missing = try zip(sources, to: partial)

        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd"
        let url = directory.appendingPathComponent("ContentManager-\(day.string(from: .now)).zip")
        if files.fileExists(atPath: url.path) {
            _ = try files.replaceItemAt(url, withItemAt: partial)
        } else {
            try files.moveItem(at: partial, to: url)
        }
        return (url, missing)
    }

    /// The archive is closed, and so complete on disk, when this returns.
    private nonisolated static func zip(_ sources: [Source], to url: URL) throws -> [String] {
        let archive = try Archive(url: url, accessMode: .create)
        func add(_ data: Data, at path: String, compression: CompressionMethod) throws {
            try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count),
                                 compressionMethod: compression) { position, size in
                data.subdata(in: Int(position)..<Int(position) + size)
            }
        }

        var items: [ArchivedItem] = []
        var missing: [String] = []
        // One cover at a time: a whole catalog of them would not fit in memory.
        for source in sources {
            var item = source.item
            if source.hasCover {
                if let file = source.coverFile, let data = try? Data(contentsOf: file) {
                    let path = "covers/\(item.id.uuidString).jpg"
                    // A JPEG does not get any smaller.
                    try add(data, at: path, compression: .none)
                    item.cover = path
                } else {
                    missing.append(item.title)
                }
            }
            items.append(item)
        }
        let catalog = CatalogArchive(
            format: CatalogArchive.formatName, version: CatalogArchive.currentVersion,
            exportedAt: .now, items: items, issues: [])
        try add(catalog.encoded(), at: "catalog.json", compression: .deflate)
        return missing
    }

    /// The export issues are those of the latest export. The file is already written, so a failure
    /// to save them is only logged: `onMissingCover` still tells the user.
    private func record(_ missing: [String], in context: ModelContext) {
        let kind = Self.issueKind
        do {
            let earlier = try context.fetch(
                FetchDescriptor<CatalogIssue>(predicate: #Predicate { $0.kind == kind }))
            earlier.forEach { context.delete($0) }
            for title in missing {
                context.insert(CatalogIssue(kind: kind, title: title,
                                            detail: "Couldn't export the cover of '\(title)'."))
            }
            try context.save()
        } catch {
            Logger(subsystem: "com.nowfrog.contentmanager", category: "transfer")
                .error("Could not save the export issues: \(String(describing: error), privacy: .public)")
        }
    }
}
