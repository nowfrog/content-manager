import Foundation
import OSLog
import SwiftData

/// Where release dates come from.
protocol ReleaseInfoProvider: Sendable {
    /// Nil when there is no online source to ask about the entry.
    func releaseInfo(section: CatalogSection, ids: OnlineIDs) async throws(ProviderError) -> ReleaseInfo?
}

/// TMDB for movies and for TV shows not linked to TVmaze (the sync gives the linked ones their
/// premiere), IGDB for games. Nothing for books, comics and mangas, or without the API key.
@MainActor
struct OnlineReleaseInfo: ReleaseInfoProvider {
    private let sources: OnlineSources

    init(sources: OnlineSources) {
        self.sources = sources
    }

    func releaseInfo(section: CatalogSection, ids: OnlineIDs) async throws(ProviderError) -> ReleaseInfo? {
        do throws(ProviderError) {
            switch section {
            case .movies:
                guard let id = ids.tmdb else { return nil }
                return try await sources.tmdb(.movie).releaseInfo(id: id)
            case .tvShows:
                guard ids.tvmaze == nil, let id = ids.tmdb else { return nil }
                return try await sources.tmdb(.tv).releaseInfo(id: id)
            case .videogames:
                guard let id = ids.igdb else { return nil }
                return try await sources.igdb().releaseInfo(gameID: id)
            case .books, .comics, .mangas:
                return nil
            }
        } catch {
            if error == .missingKey { return nil }
            throw error
        }
    }
}

/// Asks the online sources again when the Upcoming items come out (§1.2).
///
/// It writes only the release day, the year and `releaseCheckedAt`: never the title, the cover or
/// a field entered by hand.
@MainActor
struct ReleaseDateRefresher {
    private static let log = Logger(subsystem: "com.nowfrog.contentmanager", category: "releases")

    var now: () -> Date = { .now }

    /// Stops quietly when offline or cancelled. A refused key is reported with one issue, and its
    /// source is not asked again in this run.
    func run(context: ModelContext, provider: any ReleaseInfoProvider) async {
        let upcoming: [UUID]
        do {
            let status = ItemStatus.upcoming.rawValue
            upcoming = try context.fetch(FetchDescriptor<CatalogItem>(
                predicate: #Predicate { $0.statusRaw == status },
                sortBy: [SortDescriptor(\.title)])).map(\.id)
        } catch {
            Self.log.error("Could not read the Upcoming items: \(String(describing: error), privacy: .public)")
            return
        }

        var refused = Set<String>()
        for id in upcoming {
            if Task.isCancelled { return }
            // Read again each time: the user can change or delete items while a request is out.
            guard let item = upcomingItem(id, in: context), Self.isLinked(item) else { continue }
            let source = item.section == .videogames ? "IGDB" : "TMDB"
            if refused.contains(source) { continue }
            let ids = Self.onlineIDs(of: item)
            do throws(ProviderError) {
                guard let info = try await provider.releaseInfo(section: item.section, ids: ids),
                      let current = upcomingItem(id, in: context), Self.onlineIDs(of: current) == ids else {
                    continue
                }
                apply(info, to: current)
                save(context)
            } catch {
                switch error {
                case .offline:
                    return
                case .unauthorized:
                    refused.insert(source)
                    recordRefusedKey(of: source, in: context)
                case .server(0):
                    // A cancelled request.
                    break
                default:
                    Self.log.error("Release date request failed: \(String(describing: error), privacy: .public)")
                }
            }
        }
    }

    private func upcomingItem(_ id: UUID, in context: ModelContext) -> CatalogItem? {
        let status = ItemStatus.upcoming.rawValue
        return try? context.fetch(FetchDescriptor<CatalogItem>(
            predicate: #Predicate { $0.id == id && $0.statusRaw == status })).first
    }

    private static func isLinked(_ item: CatalogItem) -> Bool {
        switch item.section {
        case .movies: item.tmdbID != nil
        case .tvShows: item.tvmazeID == nil && item.tmdbID != nil
        case .videogames: item.igdbID != nil
        case .books, .comics, .mangas: false
        }
    }

    private static func onlineIDs(of item: CatalogItem) -> OnlineIDs {
        OnlineIDs(tmdb: item.tmdbID, imdb: item.imdbID, tvmaze: item.tvmazeID, igdb: item.igdbID, isbn: item.isbn)
    }

    /// A catalog with no date for the entry erases nothing.
    private func apply(_ info: ReleaseInfo, to item: CatalogItem) {
        if let day = info.day {
            item.releaseDay = day
            item.year = .year(day.year)
        } else if case .year(let year) = info.year {
            if item.releaseDay?.year != year { item.releaseDay = nil }
            item.year = info.year
        }
        item.releaseCheckedAt = now()
    }

    private func recordRefusedKey(of source: String, in context: ModelContext) {
        let kind = "online"
        let title = "\(source) key refused"
        do {
            let known = try context.fetchCount(FetchDescriptor<CatalogIssue>(predicate: #Predicate {
                $0.kind == kind && $0.title == title
            }))
            guard known == 0 else { return }
        } catch {
            Self.log.error("Could not read the issues: \(String(describing: error), privacy: .public)")
            return
        }
        context.insert(CatalogIssue(kind: kind, title: title, detail: ProviderError.unauthorized.message))
        save(context)
    }

    private func save(_ context: ModelContext) {
        do {
            try context.save()
        } catch {
            context.rollback()
            Self.log.error("Could not save release dates: \(String(describing: error), privacy: .public)")
        }
    }
}
