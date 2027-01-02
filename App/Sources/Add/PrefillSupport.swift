import Foundation
import OSLog
import SwiftData

/// The title of a game for the region picked in the form (base spec §5.3).
enum RegionalTitle {
    /// The region's official title when the result has one; for NTSC-J only in Latin script
    /// (rōmaji), never kana or kanji. Otherwise the search title, with a warning for the form.
    static func title(for region: GameRegion?, result: SearchResult) -> (title: String, warning: String?) {
        guard let region else { return (result.title, nil) }
        if let regional = result.regionalTitles[region]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !regional.isEmpty, region != .japan || isLatin(regional) {
            return (regional, nil)
        }
        return (result.title,
                "No official title found for region \(region.title) — kept '\(result.title)'. Tap to edit.")
    }

    /// Every letter is ASCII or in Latin-1 Supplement to Latin Extended-B (U+00C0–U+024F).
    static func isLatin(_ text: String) -> Bool {
        text.unicodeScalars.allSatisfy { scalar in
            !scalar.properties.isAlphabetic || scalar.isASCII || (0xC0...0x24F).contains(scalar.value)
        }
    }
}

/// Whether the catalog already has the entry a search result is about (base spec §5.3 point 7).
enum DuplicateCheck {
    /// The first item of `section` with the same online link: movies by TMDB, TV by TMDB or TVmaze,
    /// books by ISBN, games by IGDB on the same platform. Nil when `ids` has no link for the section.
    @MainActor
    static func match(section: CatalogSection, ids: OnlineIDs, platform: String,
                      in items: [CatalogItem]) -> CatalogItem? {
        items.first { item in
            guard item.section == section, !item.isDeleted else { return false }
            switch section {
            case .movies:
                return ids.tmdb != nil && item.tmdbID == ids.tmdb
            case .tvShows:
                return (ids.tmdb != nil && item.tmdbID == ids.tmdb)
                    || (ids.tvmaze != nil && item.tvmazeID == ids.tvmaze)
            case .books, .comics, .mangas:
                guard let isbn = ids.isbn.map(folded(isbn:)), !isbn.isEmpty,
                      let stored = item.isbn.map(folded(isbn:)) else { return false }
                return isbn == stored
            case .videogames:
                return ids.igdb != nil && item.igdbID == ids.igdb && samePlatform(item.platform, platform)
            }
        }
    }

    /// The same known platform whatever its spelling, or else the same text, ignoring case,
    /// diacritics and spacing.
    static func samePlatform(_ a: String, _ b: String) -> Bool {
        if let known = GamePlatform.resolve(a), known == GamePlatform.resolve(b) { return true }
        return folded(a) == folded(b)
    }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    private static func folded(isbn: String) -> String {
        isbn.filter { $0.isNumber || $0 == "X" || $0 == "x" }.uppercased()
    }
}

/// The cover of a search result, fetched when its form opens.
enum CoverDownload {
    /// The detail of the issue recorded when an item is saved without the cover it should have had.
    static func issueDetail(title: String) -> String {
        "Couldn't download the cover of '\(title)'."
    }

    /// The image's bytes: a 2xx reply that is not empty.
    static func data(from url: URL, http: any HTTPClient) async throws(ProviderError) -> Data {
        let (data, response) = try await http.reply(to: URLRequest(url: url))
        switch response.statusCode {
        case 200..<300: break
        case 401, 403: throw .unauthorized
        case 429: throw .rateLimited
        default: throw .server(response.statusCode)
        }
        guard !data.isEmpty else { throw .badData }
        return data
    }
}

/// Finds the TVmaze show of a TV show added from search, and links it.
@MainActor
struct TVmazeResolver {
    private static let log = Logger(subsystem: "com.nowfrog.contentmanager", category: "episodes")

    /// Which source a failed request went to.
    private enum Failure: Error {
        case tmdb(ProviderError)
        case tvmaze(ProviderError)
    }

    /// The TVmaze id: the result's own, or else the one TVmaze has for the show's IMDb id, then
    /// for its TheTVDB id, both asked of TMDB. Nil when none is found. If TMDB fails but the
    /// result has an IMDb id, that one is still tried.
    func resolve(_ ids: OnlineIDs, tmdb: TMDBProvider?,
                 tvmaze: any EpisodeProvider) async throws(ProviderError) -> Int? {
        do throws(Failure) {
            return try await find(ids, tmdb: tmdb, tvmaze: tvmaze)
        } catch {
            switch error {
            case .tmdb(let error), .tvmaze(let error): throw error
            }
        }
    }

    private func find(_ ids: OnlineIDs, tmdb: TMDBProvider?,
                      tvmaze: any EpisodeProvider) async throws(Failure) -> Int? {
        if let id = ids.tvmaze { return id }
        var imdb = ids.imdb
        var tvdb: Int?
        if let tmdbID = ids.tmdb, let tmdb {
            do throws(ProviderError) {
                let external = try await tmdb.externalIDs(tvID: tmdbID)
                imdb = imdb ?? external.imdb
                tvdb = external.tvdb
            } catch {
                if imdb == nil { throw .tmdb(error) }
            }
        }
        do throws(ProviderError) {
            if let imdb, let id = try await tvmaze.lookup(imdb: imdb, thetvdb: nil) { return id }
            if let tvdb { return try await tvmaze.lookup(imdb: nil, thetvdb: tvdb) }
        } catch {
            throw .tvmaze(error)
        }
        return nil
    }

    /// Resolves a newly saved show and links it with its episodes. When it cannot, an "unmatched"
    /// issue about the show says why. Nothing is recorded once the task is cancelled, or for a
    /// show deleted or linked by hand in the meantime. `syncSave` stores the link; tests make it fail.
    func link(_ show: CatalogItem, ids: OnlineIDs, tmdb: TMDBProvider?, tvmaze: any EpisodeProvider,
              context: ModelContext, notifier: any LocalNotifier, today: ReleaseDay,
              syncSave: @escaping @MainActor (ModelContext) throws -> Void = { try $0.save() }) async {
        let reason: String
        do throws(Failure) {
            if let id = try await find(ids, tmdb: tmdb, tvmaze: tvmaze) {
                // A link made by hand while the lookup was out stays.
                guard !Task.isCancelled, isLive(show), show.tvmazeID == nil || show.tvmazeID == id else { return }
                let sync = EpisodeSync(provider: tvmaze, context: context, notifier: notifier, save: syncSave)
                do throws(ProviderError) {
                    if try await sync.link(show, to: id, today: today) { return }
                } catch {
                    throw .tvmaze(error)
                }
                // Not saved: `EpisodeSync` has recorded why; this says how to link it later.
                Self.log.error("The link of a show added from search could not be saved")
                reason = "couldn't save the link. Use Link to TVmaze… on its page."
            } else {
                reason = "TVmaze didn't find it."
            }
        } catch {
            switch error {
            case .tmdb: reason = "couldn't reach TMDB. Use Link to TVmaze… on its page."
            case .tvmaze: reason = "couldn't reach TVmaze. Use Link to TVmaze… on its page."
            }
        }
        // A cancelled request fails like an unreachable server: it is not the show's problem.
        guard !Task.isCancelled else { return }
        // The show can have been deleted, or linked by hand, while the requests were out.
        guard isLive(show), show.tvmazeID == nil else { return }
        context.insert(CatalogIssue(kind: "unmatched", title: show.title,
                                    detail: "'\(show.title)' isn't linked to TVmaze: \(reason)", itemID: show.id))
        do {
            try context.save()
        } catch {
            context.rollback()
            Self.log.error("Could not record the unlinked show: \(String(describing: error), privacy: .public)")
        }
    }

    private func isLive(_ show: CatalogItem) -> Bool {
        !show.isDeleted && show.modelContext != nil
    }
}
