import Foundation
import OSLog
import SwiftData

enum ImportMode {
    /// The file's items take the place of the catalog's.
    case replace
    /// The file's items are added, except those the catalog already has.
    case merge
}

struct ImportSummary: Equatable {
    var added: Int
    var duplicatesSkipped: Int
    /// Items of the file that could not be imported at all.
    var skipped: Int
    var coversAdded: Int
    var issues: Int
}

extension ImportSummary {
    /// The heading of the result.
    var title: String { "Imported \(Self.count(added, "item"))" }

    /// What else there is to say; empty when everything was added.
    var message: String {
        var lines: [String] = []
        if duplicatesSkipped > 0 { lines.append("\(Self.count(duplicatesSkipped, "duplicate")) skipped") }
        if issues > 0 { lines.append("\(Self.count(issues, "issue")) — see Settings › Issues") }
        return lines.joined(separator: "\n")
    }

    private static func count(_ number: Int, _ noun: String) -> String {
        "\(number) \(noun)\(number == 1 ? "" : "s")"
    }
}

/// A cover that stopped the import, named by its item.
struct CoverImportError: LocalizedError {
    let title: String
    let underlying: any Error

    var errorDescription: String? {
        "Couldn't import the cover of '\(title)'. \(underlying.localizedDescription)"
    }
}

/// Adds an export's items to the catalog: all of them, or nothing if anything fails.
@MainActor
final class CatalogImporter {
    private static let logger = Logger(subsystem: "com.nowfrog.contentmanager", category: "transfer")
    private let context: ModelContext
    private let coverStore: CoverStore
    private let save: (ModelContext) throws -> Void

    /// `context` should be one of its own: a failed import rolls it back. `save` is for tests.
    init(context: ModelContext, coverStore: CoverStore,
         save: @escaping (ModelContext) throws -> Void = { try $0.save() }) {
        self.context = context
        self.coverStore = coverStore
        self.save = save
    }

    /// `progress` goes up to 1 as the covers are stored.
    func run(_ reader: ArchiveReader, mode: ImportMode,
             progress: @escaping @MainActor (Double) -> Void) async throws -> ImportSummary {
        let archive = try reader.catalog()
        let plan = ImportPlan.make(from: archive)
        let items = mode == .merge ? try withoutDuplicates(plan.items) : plan.items
        var issues = try kept(plan, of: archive, importing: items, mode: mode)
        /// The file names of the covers stored so far, by item.
        var covers: [UUID: String] = [:]
        var oldCovers: [String] = []
        var issueCount = 0
        do {
            // One cover at a time: a whole catalog of them would not fit in memory.
            let withCover = items.compactMap { item in item.coverPath.map { (item: item, path: $0) } }
            for (index, (item, path)) in withCover.enumerated() {
                do {
                    covers[item.id] = try await encode(reader.coverData(at: path))
                } catch CoverError.notAnImage {
                    Self.logger.error("Not an image, the cover of: \(item.title)")
                    issues.append(ArchivedIssue(kind: "import", title: item.title,
                                                detail: "Couldn't use the cover of '\(item.title)'.",
                                                itemID: item.id))
                } catch {
                    Self.logger.error("Could not import the cover of: \(item.title)")
                    throw CoverImportError(title: item.title, underlying: error)
                }
                progress(Double(index + 1) / Double(withCover.count))
            }
            if withCover.isEmpty { progress(1) }

            // Items with an id of the file are rewritten rather than deleted and inserted again:
            // the id is unique.
            var replaced: [UUID: CatalogItem] = [:]
            if mode == .replace {
                for item in try context.fetch(FetchDescriptor<CatalogItem>()) {
                    replaced[item.id] = item
                    if let cover = item.coverFileName { oldCovers.append(cover) }
                }
            }
            for planned in items {
                let item: CatalogItem
                if let existing = replaced.removeValue(forKey: planned.id) {
                    item = existing
                } else {
                    item = CatalogItem(section: planned.section, title: planned.title)
                    item.id = planned.id
                    context.insert(item)
                }
                write(planned, to: item)
                item.coverFileName = covers[planned.id]
            }
            replaced.values.forEach { context.delete($0) }
            issueCount = try store(issues, mode: mode)
            try save(context)
        } catch {
            Self.logger.error("Import failed: \(String(describing: error), privacy: .public)")
            context.rollback()
            covers.values.forEach { ItemDraft.deleteCover($0, in: coverStore) }
            throw error
        }
        oldCovers.forEach { ItemDraft.deleteCover($0, in: coverStore) }

        return ImportSummary(added: items.count,
                             duplicatesSkipped: plan.items.count - items.count,
                             skipped: archive.items.count - plan.items.count,
                             coversAdded: covers.count,
                             issues: issueCount)
    }

    /// The plan's issues, about nothing that is not in the catalog after the import: those found
    /// about an item skipped as a duplicate go, and those of the file naming no item are unlinked.
    private func kept(_ plan: ImportPlan, of archive: CatalogArchive, importing items: [ImportPlan.PlannedItem],
                      mode: ImportMode) throws -> [ArchivedIssue] {
        var present = Set(items.map(\.id))
        let skipped = Set(plan.items.map(\.id)).subtracting(present)
        if mode == .merge {
            present.formUnion(try context.fetch(FetchDescriptor<CatalogItem>()).map(\.id))
        }
        // The plan puts the file's issues first, then its own.
        let ofFile = plan.issues.prefix(archive.issues.count).map { issue in
            var issue = issue
            if let id = issue.itemID, !present.contains(id) { issue.itemID = nil }
            return issue
        }
        let found = plan.issues.dropFirst(archive.issues.count).filter { issue in
            issue.itemID.map { !skipped.contains($0) } ?? true
        }
        return ofFile + found
    }

    /// Replace clears what earlier imports reported; Merge adds no issue twice. Returns how many
    /// were added.
    private func store(_ issues: [ArchivedIssue], mode: ImportMode) throws -> Int {
        struct Key: Hashable {
            let kind, title, detail: String
        }
        var known: Set<Key> = []
        for stored in try context.fetch(FetchDescriptor<CatalogIssue>()) {
            switch mode {
            case .replace:
                if stored.kind == "import" || stored.kind == "unmatched" { context.delete(stored) }
            case .merge:
                known.insert(Key(kind: stored.kind, title: stored.title, detail: stored.detail))
            }
        }
        var added = 0
        for issue in issues {
            if mode == .merge,
               !known.insert(Key(kind: issue.kind, title: issue.title, detail: issue.detail)).inserted {
                continue
            }
            context.insert(CatalogIssue(kind: issue.kind, title: issue.title, detail: issue.detail,
                                        itemID: issue.itemID))
            added += 1
        }
        return added
    }

    /// Resizing and encoding are slow: they run off the main actor.
    private func encode(_ data: Data) async throws -> String {
        #if DEBUG
        // The UI test that leaves the app needs an import still running when it does, however
        // fast the machine.
        if ProcessInfo.processInfo.arguments.contains("-uiTestingImportFixtureCount") {
            try await Task.sleep(for: .milliseconds(150))
        }
        #endif
        let coverStore = coverStore
        return try await Task.detached(priority: .userInitiated) {
            try coverStore.save(imageData: data)
        }.value
    }

    /// What two items share when they are the same work, whatever their ids. Volumes are
    /// compared apart: one that is missing matches any.
    private struct Work: Hashable {
        let section: CatalogSection
        let title: String
        let year: String
        let platform: String

        init(section: CatalogSection, title: String, year: ItemYear, platform: String) {
            self.section = section
            self.title = Self.folded(title)
            self.year = year.displayText
            self.platform = section == .videogames ? Self.folded(platform) : ""
        }

        static func folded(_ text: String) -> String {
            ItemDraft.normalized(text).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        }
    }

    private func withoutDuplicates(_ items: [ImportPlan.PlannedItem]) throws -> [ImportPlan.PlannedItem] {
        let existing = try context.fetch(FetchDescriptor<CatalogItem>())
        let ids = Set(existing.map(\.id))
        var volumes: [Work: Set<String>] = [:]
        for item in existing {
            let work = Work(section: item.section, title: item.title, year: item.year, platform: item.platform)
            volumes[work, default: []].insert(Work.folded(item.volume))
        }
        return items.filter { item in
            guard !ids.contains(item.id) else { return false }
            let work = Work(section: item.section, title: item.title, year: item.year, platform: item.platform)
            guard let found = volumes[work] else { return true }
            let volume = Work.folded(item.volume)
            return !(volume.isEmpty || found.contains("") || found.contains(volume))
        }
    }

    private func write(_ planned: ImportPlan.PlannedItem, to item: CatalogItem) {
        item.section = planned.section
        item.title = planned.title
        item.year = planned.year
        item.status = planned.status
        item.notes = planned.notes
        item.dateAdded = planned.dateAdded
        item.authors = planned.authors
        item.series = planned.series
        item.volume = planned.volume
        item.language = planned.language
        item.directors = planned.directors
        item.actors = planned.actors
        item.platform = planned.platform
        item.region = planned.region
        item.tmdbID = planned.tmdbID
        item.imdbID = planned.imdbID
        item.tvmazeID = planned.tvmazeID
        item.igdbID = planned.igdbID
        item.isbn = planned.isbn
        item.tvNextEpisode = planned.tvNextEpisode
        item.tvAllAiredWatched = planned.tvAllAiredWatched
        item.releaseDay = planned.releaseDay
        item.tvShowStatus = planned.show?.status
        item.tvRuntime = planned.show?.runtime
        item.tvNetwork = planned.show?.network
        item.tvmazeUpdated = planned.show?.tvmazeUpdated
        // A rewritten item is due for a new release check.
        item.releaseCheckedAt = nil
        // The file's episodes take the place of those of a rewritten item.
        for episode in Array(item.episodes) { context.delete(episode) }
        for source in planned.episodes {
            let episode = TVEpisode(season: source.season, number: source.number, title: source.title,
                                    airDateISO: source.airDate?.iso, watched: source.watched,
                                    tvmazeID: source.tvmazeID)
            context.insert(episode)
            episode.show = item
        }
    }
}
