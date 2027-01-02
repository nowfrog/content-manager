import Synchronization
@testable import ContentManager

/// Shows kept in memory instead of TVmaze. An id it does not have answers `.server(404)`.
final class FakeEpisodeProvider: EpisodeProvider {
    private struct State {
        var shows: [Int: ShowDetails] = [:]
        var updates: [Int: Int] = [:]
        var lookups: [String: Int] = [:]
        var error: ProviderError?
        var showErrors: [Int: [ProviderError]] = [:]
        var fetchedIDs: [Int] = []
        var requestedWindows: [UpdatesWindow] = []
        var lookupCalls: [String] = []
    }

    private let state: Mutex<State>

    init(_ shows: [ShowDetails] = [], updates: [Int: Int] = [:]) {
        state = Mutex(State(
            shows: Dictionary(shows.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last }),
            updates: updates))
    }

    /// Adds the show, or replaces the one with its id.
    func set(_ show: ShowDetails) {
        state.withLock { $0.shows[show.id] = show }
    }

    func setUpdates(_ updates: [Int: Int]) {
        state.withLock { $0.updates = updates }
    }

    /// Maps an IMDb id to a show id for `lookup`.
    func setLookup(imdb: String, to id: Int) {
        state.withLock { $0.lookups["imdb:\(imdb)"] = id }
    }

    /// Maps a TheTVDB id to a show id for `lookup`.
    func setLookup(thetvdb: Int, to id: Int) {
        state.withLock { $0.lookups["tvdb:\(thetvdb)"] = id }
    }

    /// What `lookup` was asked, in order: "imdb:<id>" and "tvdb:<id>", both in one call.
    var lookupCalls: [String] {
        state.withLock { $0.lookupCalls }
    }

    /// Every later request fails with `error`, or none does when it is nil.
    func fail(with error: ProviderError?) {
        state.withLock { $0.error = error }
    }

    /// The next requests for the show `id` fail with `errors`, one each, before it answers again.
    func fail(id: Int, with errors: ProviderError...) {
        state.withLock { $0.showErrors[id, default: []] += errors }
    }

    /// The ids `show(id:)` was asked for, in order.
    var fetchedIDs: [Int] {
        state.withLock { $0.fetchedIDs }
    }

    /// The windows `updatedShows` was asked for, in order.
    var requestedWindows: [UpdatesWindow] {
        state.withLock { $0.requestedWindows }
    }

    func show(id: Int) async throws(ProviderError) -> ShowDetails {
        let result: Result<ShowDetails, ProviderError> = state.withLock { state in
            state.fetchedIDs.append(id)
            if let error = state.error { return .failure(error) }
            if let error = state.showErrors[id]?.first {
                state.showErrors[id]?.removeFirst()
                return .failure(error)
            }
            guard let show = state.shows[id] else { return .failure(.server(404)) }
            return .success(show)
        }
        return try result.get()
    }

    func searchShows(_ q: String) async throws(ProviderError) -> [SearchResult] {
        let result: Result<[SearchResult], ProviderError> = state.withLock { state in
            if let error = state.error { return .failure(error) }
            let hits = state.shows.values
                .filter { $0.name.localizedCaseInsensitiveContains(q) }
                .sorted { $0.id < $1.id }
                .map { show in
                    SearchResult(
                        id: "tvmaze:\(show.id)", title: show.name,
                        year: show.premiered.map { .year($0.year) } ?? .none,
                        releaseDay: show.premiered, coverURL: nil, platforms: [],
                        ids: OnlineIDs(tvmaze: show.id), regionalTitles: [:])
                }
            return .success(hits)
        }
        return try result.get()
    }

    func updatedShows(_ window: UpdatesWindow) async throws(ProviderError) -> [Int: Int] {
        let result: Result<[Int: Int], ProviderError> = state.withLock { state in
            state.requestedWindows.append(window)
            if let error = state.error { return .failure(error) }
            return .success(state.updates)
        }
        return try result.get()
    }

    func lookup(imdb: String?, thetvdb: Int?) async throws(ProviderError) -> Int? {
        let result: Result<Int?, ProviderError> = state.withLock { state in
            let keys = [imdb.map { "imdb:\($0)" }, thetvdb.map { "tvdb:\($0)" }].compactMap { $0 }
            state.lookupCalls.append(keys.joined(separator: " "))
            if let error = state.error { return .failure(error) }
            let lookups = state.lookups
            return .success(keys.compactMap { lookups[$0] }.first)
        }
        return try result.get()
    }
}
