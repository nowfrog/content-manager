import Foundation
import Observation

/// The online search of the add screen (§5). It searches once the typing pauses, and shows only
/// the reply to what is asked now: a reply, or an error, for an older query is dropped.
@MainActor @Observable
final class AddSearchModel {
    enum State: Equatable {
        case idle, searching
        case results([SearchResult])
        case noResults
        case message(String)
    }

    let section: CatalogSection
    private(set) var state = State.idle

    /// Every change cancels the pending search and schedules one after the pause. Spaces at
    /// either end do not count: the same search is not made again.
    var query: String {
        get { text }
        set {
            guard newValue != text else { return }
            let sameSearch = Self.trimmed(newValue) == Self.trimmed(text)
            text = newValue
            if !sameSearch { schedule() }
        }
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var text = ""
    private let provider: Result<any MetadataProvider, ProviderError>
    private let isbn: (any ISBNLookup)?
    private let catalogKeys: Set<String>
    private let debounce: Duration
    private let sleep: @Sendable (Duration) async throws -> Void
    @ObservationIgnored private var pending: Task<Void, Never>?
    /// Counts the requests: only the reply to the latest one is shown.
    @ObservationIgnored private var generation = 0

    init(section: CatalogSection,
         provider: Result<any MetadataProvider, ProviderError>,
         isbn: (any ISBNLookup)?,
         catalogKeys: Set<String>,
         debounce: Duration = .milliseconds(400),
         sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.section = section
        self.provider = provider
        self.isbn = isbn
        self.catalogKeys = catalogKeys
        self.debounce = debounce
        self.sleep = sleep
    }

    /// The online links of the items, in the form of `SearchResult.catalogKey`.
    static func catalogKeys(of items: [CatalogItem]) -> Set<String> {
        var keys = Set<String>()
        for item in items {
            if let id = item.tmdbID { keys.insert("tmdb:\(id)") }
            if let id = item.tvmazeID { keys.insert("tvmaze:\(id)") }
            if let id = item.igdbID { keys.insert("igdb:\(id)") }
            if let isbn = item.isbn, !isbn.isEmpty { keys.insert("isbn:\(isbn)") }
        }
        return keys
    }

    func isInCatalog(_ result: SearchResult) -> Bool {
        catalogKeys.contains(result.catalogKey)
    }

    /// Looks the scanned code up at once, without the pause of the typing.
    func scanned(isbn code: String) {
        guard let isbn else { return }
        text = code
        let request = begin()
        state = .searching
        pending = Task { [weak self] in
            let reply: Result<[SearchResult], ProviderError>
            do throws(ProviderError) {
                reply = .success(try await isbn.lookup(isbn: code))
            } catch {
                reply = .failure(error)
            }
            self?.apply(reply, to: request)
        }
    }

    private func schedule() {
        let request = begin()
        let trimmed = Self.trimmed(text)
        guard !trimmed.isEmpty else {
            state = .idle
            return
        }
        let provider: any MetadataProvider
        switch self.provider {
        case .success(let source):
            provider = source
        case .failure(let error):
            // Nothing to wait for: no request can be made.
            state = .message(error.message)
            return
        }
        state = .searching
        let debounce = debounce
        let sleep = sleep
        pending = Task { [weak self] in
            do {
                try await sleep(debounce)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            let reply: Result<[SearchResult], ProviderError>
            do throws(ProviderError) {
                reply = .success(try await provider.search(trimmed))
            } catch {
                reply = .failure(error)
            }
            self?.apply(reply, to: request)
        }
    }

    /// Ends the search before and numbers the new one.
    private func begin() -> Int {
        pending?.cancel()
        pending = nil
        generation += 1
        return generation
    }

    /// A cancelled or superseded request's reply is not news: a cancellation even comes back
    /// as an error (`.server(0)`).
    private func apply(_ reply: Result<[SearchResult], ProviderError>, to request: Int) {
        guard request == generation, !Task.isCancelled else { return }
        pending = nil
        switch reply {
        case .success(let results):
            state = results.isEmpty ? .noResults : .results(results)
        case .failure(let error):
            state = .message(error.message)
        }
    }
}
