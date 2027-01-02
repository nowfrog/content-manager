import Foundation
import OSLog
import SwiftData

/// The values of the add/edit form, kept apart from the model until Save.
struct ItemDraft: Equatable {
    var title = ""
    var yearText = ""
    var notes = ""
    var series = ""
    var volume = ""
    var language = ""
    var platform = ""
    var authors: [String] = []
    var directors: [String] = []
    var actors: [String] = []
    var region: GameRegion?
    /// Shown, and stored, only while the status is Upcoming.
    var releaseDay: ReleaseDay?
    /// A newly picked image, stored when the draft is saved.
    var pendingCoverData: Data?
    var removeCover = false
    /// The online links, stored with a new item only: an edit never changes them.
    var onlineIDs = OnlineIDs()

    private let section: CatalogSection
    /// Nil until the user picks a status.
    private var chosenStatus: ItemStatus?

    /// What an edited item had when the editor opened. Only what the user changed since is written
    /// back, so a check or a sync that moved the item meanwhile is not undone (final review M1).
    private struct Opened: Equatable {
        let status: ItemStatus
        let yearText: String
        let releaseDay: ReleaseDay?

        /// Not something the user edits: two drafts with the same values are equal.
        static func == (lhs: Opened, rhs: Opened) -> Bool { true }
    }

    /// Nil for a new item, where everything counts as changed.
    private var opened: Opened?

    /// Until one is picked, the status is the section's default for the year typed so far.
    var status: ItemStatus {
        get {
            chosenStatus ?? section.defaultStatus(
                for: ItemYear.parse(yearText) ?? ItemYear.none,
                currentYear: Calendar(identifier: .gregorian).component(.year, from: .now))
        }
        set { chosenStatus = newValue }
    }

    /// A `status` given here counts as picked.
    init(section: CatalogSection, status: ItemStatus? = nil) {
        self.section = section
        chosenStatus = status
    }

    /// A new draft started from an online search result (§5): only its title, its year (or its day,
    /// if it is still to come) and its online links are taken; the rest is the user's to fill in,
    /// a game's platform and region included.
    ///
    /// It is Upcoming when the day is after `today`, or the year is TBA or after this one; otherwise
    /// it has the passed `status`, or the section's released one.
    init(section: CatalogSection, status: ItemStatus? = nil, prefill: SearchResult?,
         today: ReleaseDay = AppDay.today()) {
        self.init(section: section, status: status)
        guard let prefill else { return }
        title = Self.normalized(prefill.title)
        onlineIDs = prefill.ids
        let isUpcoming: Bool
        if let day = prefill.releaseDay, day > today {
            releaseDay = day
            yearText = ItemYear.year(day.year).displayText
            isUpcoming = true
        } else {
            yearText = prefill.year.displayText
            switch prefill.year {
            case .tba: isUpcoming = true
            case .year(let year): isUpcoming = year > today.year
            case .none: isUpcoming = false
            }
        }
        chosenStatus = isUpcoming ? .upcoming : status ?? section.releasedStatus
    }

    init(item: CatalogItem) {
        section = item.section
        chosenStatus = item.status
        title = item.title
        yearText = item.year.displayText
        notes = item.notes
        series = item.series
        volume = item.volume
        language = item.language
        platform = item.platform
        authors = item.authors
        directors = item.directors
        actors = item.actors
        region = item.region
        releaseDay = item.releaseDay
        onlineIDs = OnlineIDs(tmdb: item.tmdbID, imdb: item.imdbID, tvmaze: item.tvmazeID,
                              igdb: item.igdbID, isbn: item.isbn)
        opened = Opened(status: item.status, yearText: yearText, releaseDay: item.releaseDay)
    }

    /// Sets the day picked in the editor, and the year to its year.
    mutating func setReleaseDay(_ day: ReleaseDay) {
        // The new year must not move an untouched status off Upcoming, hiding the day.
        chosenStatus = status
        releaseDay = day
        yearText = ItemYear.year(day.year).displayText
    }

    var titleMessage: String? {
        Self.normalized(title).isEmpty ? "Title is required" : nil
    }

    var yearMessage: String? {
        ItemYear.parse(yearText) == nil ? "Enter a 4-digit year or TBA" : nil
    }

    /// Nil when the draft can be saved.
    var validationMessage: String? { titleMessage ?? yearMessage }

    /// Writes the draft to an item of the catalog and saves it. The old cover files are
    /// deleted only once the change is stored. Throws `ItemGone`, leaving no new files,
    /// if the item was deleted in the meantime.
    ///
    /// A TV show's new status is set by `ShowTicks`, once the other fields are stored, and what
    /// the screen must then do is returned. If only that fails to save, the other fields stay.
    @discardableResult
    @MainActor
    func apply(to item: CatalogItem, coverStore: CoverStore,
               today: ReleaseDay = AppDay.today()) async throws -> StatusFollowUp {
        try checkValid()
        let isShow = item.section == .tvShows
        try await Self.commit(to: item, coverData: pendingCoverData, removeCover: removeCover,
                              coverStore: coverStore) { write(to: $0, includingStatus: !isShow) }
        guard isShow, statusChanged, item.status != status, let context = item.modelContext else { return .none }
        let followUp = ShowTicks.setStatus(status, of: item, today: today)
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        return followUp
    }

    /// Replaces an item's cover, or removes it when `data` is nil, and saves. Nothing else is
    /// validated or rewritten, so it works on any stored item. Cover files and errors are
    /// handled as in `apply`.
    @MainActor
    static func changeCover(of item: CatalogItem, to data: Data?, coverStore: CoverStore) async throws {
        try await commit(to: item, coverData: data, removeCover: data == nil,
                         coverStore: coverStore) { _ in }
    }

    /// Stores the new cover, then changes the item and saves it.
    @MainActor
    private static func commit(to item: CatalogItem, coverData: Data?, removeCover: Bool,
                               coverStore: CoverStore, changes: (CatalogItem) -> Void) async throws {
        let newCover = try await store(coverData, in: coverStore)
        // The item can be deleted while the cover is being encoded.
        guard let context = item.modelContext, !item.isDeleted else {
            if let newCover { deleteCover(newCover, in: coverStore) }
            throw ItemGone()
        }
        let oldCover = item.coverFileName
        changes(item)
        if newCover != nil || removeCover { item.coverFileName = newCover }
        do {
            try context.save()
        } catch {
            context.rollback()
            if let newCover { deleteCover(newCover, in: coverStore) }
            throw error
        }
        if let oldCover, oldCover != item.coverFileName { deleteCover(oldCover, in: coverStore) }
    }

    /// A new item with the draft's values, not yet inserted in a context.
    @MainActor
    func makeItem(section: CatalogSection, coverStore: CoverStore) async throws -> CatalogItem {
        try checkValid()
        let cover = try await Self.store(pendingCoverData, in: coverStore)
        let item = CatalogItem(section: section, title: "")
        write(to: item, includingIDs: true)
        item.coverFileName = cover
        return item
    }

    /// Makes the new item, inserts it in `context` and saves it. If the cover of its search result
    /// could not be downloaded, an "online" issue about the item says so, saved with it. If saving
    /// fails, neither stays in the context and the new cover files are deleted.
    @discardableResult
    @MainActor
    func insert(into context: ModelContext, section: CatalogSection, coverStore: CoverStore,
                coverDownloadFailed: Bool = false) async throws -> CatalogItem {
        let item = try await makeItem(section: section, coverStore: coverStore)
        context.insert(item)
        var issue: CatalogIssue?
        if coverDownloadFailed {
            let new = CatalogIssue(kind: "online", title: item.title,
                                   detail: CoverDownload.issueDetail(title: item.title), itemID: item.id)
            context.insert(new)
            issue = new
        }
        do {
            try context.save()
        } catch {
            if let issue { context.delete(issue) }
            context.delete(item)
            if let cover = item.coverFileName { Self.deleteCover(cover, in: coverStore) }
            throw error
        }
        return item
    }

    /// Deletes a cover that no item uses any more. A failure only leaves a stray file, so it is logged.
    static func deleteCover(_ fileName: String, in coverStore: CoverStore) {
        do {
            try coverStore.delete(fileName: fileName)
        } catch {
            Logger(subsystem: "com.nowfrog.contentmanager", category: "covers")
                .error("Could not delete cover: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func checkValid() throws {
        if let validationMessage { throw InvalidDraft(message: validationMessage) }
    }

    /// Resizing and encoding are slow: they run off the main actor.
    private static func store(_ data: Data?, in coverStore: CoverStore) async throws -> String? {
        guard let data else { return nil }
        return try await Task.detached(priority: .userInitiated) {
            try coverStore.save(imageData: data)
        }.value
    }

    private var statusChanged: Bool { opened.map { $0.status != status } ?? true }

    private var yearChanged: Bool {
        opened.map { ItemYear.parse($0.yearText) != ItemYear.parse(yearText) } ?? true
    }

    private var dayChanged: Bool { opened.map { $0.releaseDay != releaseDay } ?? true }

    @MainActor
    private func write(to item: CatalogItem, includingStatus: Bool = true, includingIDs: Bool = false) {
        item.title = Self.normalized(title)
        if yearChanged { item.year = ItemYear.parse(yearText) ?? ItemYear.none }
        if includingStatus, statusChanged { item.status = status }
        item.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        item.series = Self.normalized(series)
        item.volume = Self.normalized(volume)
        item.language = Self.normalized(language)
        item.platform = Self.normalized(platform)
        item.authors = Self.normalized(authors)
        item.directors = Self.normalized(directors)
        item.actors = Self.normalized(actors)
        item.region = region
        if includingIDs {
            item.tmdbID = onlineIDs.tmdb
            item.imdbID = onlineIDs.imdb
            item.tvmazeID = onlineIDs.tvmaze
            item.igdbID = onlineIDs.igdb
            item.isbn = onlineIDs.isbn.map { Self.normalized($0) }.flatMap { $0.isEmpty ? nil : $0 }
        }
        // Otherwise a stored day stays as it is.
        if status == .upcoming {
            if dayChanged { item.releaseDay = releaseDay }
            // The day's year wins, taken from the item so that a refreshed day is not overridden.
            if dayChanged || yearChanged || statusChanged, let day = item.releaseDay {
                item.year = .year(day.year)
            }
        }
    }

    /// Trimmed, with each run of whitespace turned into one space.
    static func normalized(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func normalized(_ names: [String]) -> [String] {
        names.map { normalized($0) }.filter { !$0.isEmpty }
    }
}

struct ItemGone: LocalizedError {
    var errorDescription: String? { "This item was deleted, so the changes weren't saved." }
}

struct InvalidDraft: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
