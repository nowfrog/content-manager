import AVFoundation
import Foundation
import Synchronization
import Testing
@testable import ContentManager

/// Stands in for the pause in the typing: every sleep waits until the test opens the gate,
/// and a cancelled sleep throws at once, as `Task.sleep` does.
private final class SleepGate: Sendable {
    private struct State {
        var waiting: [UUID: CheckedContinuation<Void, any Error>] = [:]
        var started = 0
    }

    private let state = Mutex(State())

    var waitingCount: Int { state.withLock { $0.waiting.count } }
    /// How many sleeps were asked for, cancelled ones included.
    var startedCount: Int { state.withLock { $0.started } }

    func sleep(_: Duration) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let cancelled = state.withLock { state -> Bool in
                    state.started += 1
                    if Task.isCancelled { return true }
                    state.waiting[id] = continuation
                    return false
                }
                if cancelled { continuation.resume(throwing: CancellationError()) }
            }
        } onCancel: {
            let continuation = state.withLock { $0.waiting.removeValue(forKey: id) }
            continuation?.resume(throwing: CancellationError())
        }
    }

    /// Ends every sleep now waiting.
    func open() {
        let waiting = state.withLock { state in
            defer { state.waiting = [:] }
            return Array(state.waiting.values)
        }
        for continuation in waiting { continuation.resume() }
    }
}

/// Answers from a table and records every request. A held query waits, even when its task is
/// cancelled, until the test releases it: it is a reply that comes back late.
private final class RecordingProvider: MetadataProvider, ISBNLookup {
    private struct State {
        var answers: [String: Result<[SearchResult], ProviderError>] = [:]
        var held: [String: CheckedContinuation<Void, Never>] = [:]
        var holding: Set<String> = []
        var queries: [String] = []
        var lookups: [String] = []
        var replied: [String] = []
    }

    private let state = Mutex(State())

    init(_ answers: [String: Result<[SearchResult], ProviderError>] = [:]) {
        state.withLock { $0.answers = answers }
    }

    var queries: [String] { state.withLock { $0.queries } }
    var lookups: [String] { state.withLock { $0.lookups } }
    /// The queries whose reply has been handed back.
    var replied: [String] { state.withLock { $0.replied } }

    func hold(_ query: String) {
        state.withLock { _ = $0.holding.insert(query) }
    }

    func release(_ query: String) {
        let continuation = state.withLock { state in
            state.holding.remove(query)
            return state.held.removeValue(forKey: query)
        }
        continuation?.resume()
    }

    func search(_ query: String) async throws(ProviderError) -> [SearchResult] {
        let isHeld = state.withLock { state in
            state.queries.append(query)
            return state.holding.contains(query)
        }
        if isHeld {
            await withCheckedContinuation { continuation in
                let stillHeld = state.withLock { state -> Bool in
                    guard state.holding.contains(query) else { return false }
                    state.held[query] = continuation
                    return true
                }
                if !stillHeld { continuation.resume() }
            }
        }
        return try answer(query)
    }

    func lookup(isbn: String) async throws(ProviderError) -> [SearchResult] {
        state.withLock { $0.lookups.append(isbn) }
        return try answer(isbn)
    }

    private func answer(_ query: String) throws(ProviderError) -> [SearchResult] {
        let answer = state.withLock { state in
            state.replied.append(query)
            return state.answers[query] ?? .success([])
        }
        return try answer.get()
    }
}

private func result(_ title: String, tmdb: Int? = nil, isbn: String? = nil) -> SearchResult {
    SearchResult(id: "\(title)-\(tmdb ?? 0)", title: title, year: .year(2020), releaseDay: nil,
                 coverURL: nil, platforms: [],
                 ids: OnlineIDs(tmdb: tmdb, isbn: isbn), regionalTitles: [:])
}

/// Waits, for up to two seconds, until the condition holds.
@MainActor
private func eventually(_ condition: () -> Bool,
                        sourceLocation: SourceLocation = #_sourceLocation) async {
    for _ in 0..<200 {
        if condition() { return }
        try? await Task.sleep(for: .milliseconds(10))
    }
    Issue.record("condition never held", sourceLocation: sourceLocation)
}

@MainActor
private func makeModel(_ provider: RecordingProvider, gate: SleepGate,
                       section: CatalogSection = .movies,
                       catalogKeys: Set<String> = []) -> AddSearchModel {
    AddSearchModel(section: section, provider: .success(provider), isbn: provider,
                   catalogKeys: catalogKeys, sleep: { try await gate.sleep($0) })
}

@MainActor @Test func fastTypingSearchesOnceForTheLastQuery() async {
    let found = [result("Sample Movie", tmdb: 1)]
    let provider = RecordingProvider(["abc": .success(found)])
    let gate = SleepGate()
    let model = makeModel(provider, gate: gate)

    model.query = "a"
    model.query = "ab"
    model.query = "abc"
    #expect(model.state == .searching)
    await eventually { gate.startedCount == 3 && gate.waitingCount == 1 }
    #expect(provider.queries.isEmpty, "searched before the pause in the typing")

    gate.open()
    await eventually { model.state == .results(found) }
    #expect(provider.queries == ["abc"])
}

@MainActor @Test func aStaleResponseNeverReplacesNewerResults() async {
    let old = [result("Old Sample", tmdb: 1)]
    let new = [result("New Sample", tmdb: 2)]
    let provider = RecordingProvider(["old": .success(old), "new": .success(new)])
    provider.hold("old")
    let gate = SleepGate()
    let model = makeModel(provider, gate: gate)

    model.query = "old"
    await eventually { gate.waitingCount == 1 }
    gate.open()
    await eventually { provider.queries == ["old"] }

    model.query = "new"
    await eventually { gate.waitingCount == 1 }
    gate.open()
    await eventually { model.state == .results(new) }

    provider.release("old")
    await eventually { provider.replied.contains("old") }
    for _ in 0..<10 { await Task.yield() }
    try? await Task.sleep(for: .milliseconds(50))
    #expect(model.state == .results(new))
}

@MainActor @Test func aCancelledSearchShowsNoError() async {
    let provider = RecordingProvider(["old": .failure(.server(0))])
    provider.hold("old")
    let gate = SleepGate()
    let model = makeModel(provider, gate: gate)

    model.query = "old"
    await eventually { gate.waitingCount == 1 }
    gate.open()
    await eventually { provider.queries == ["old"] }

    // Cleared while the request is out: its failure is the cancelled search's, not news.
    model.query = ""
    #expect(model.state == .idle)
    provider.release("old")
    await eventually { provider.replied.contains("old") }
    for _ in 0..<10 { await Task.yield() }
    try? await Task.sleep(for: .milliseconds(50))
    #expect(model.state == .idle)
}

@MainActor @Test func missingKeyShowsTheMessageWithoutARequest() async {
    let gate = SleepGate()
    let model = AddSearchModel(section: .movies, provider: .failure(.missingKey), isbn: nil,
                               catalogKeys: [], sleep: { try await gate.sleep($0) })

    model.query = "Sample"
    #expect(model.state == .message("Add your API key in Settings"))
    try? await Task.sleep(for: .milliseconds(50))
    #expect(gate.startedCount == 0)
    #expect(model.state == .message("Add your API key in Settings"))

    model.query = ""
    #expect(model.state == .idle)
}

@MainActor @Test func offlineShowsYoureOffline() async {
    let provider = RecordingProvider(["Sample": .failure(.offline)])
    let gate = SleepGate()
    let model = makeModel(provider, gate: gate)

    model.query = "Sample"
    await eventually { gate.waitingCount == 1 }
    gate.open()
    await eventually { model.state == .message("You're offline") }
}

@MainActor @Test func nothingFoundIsNoResults() async {
    let provider = RecordingProvider()
    let gate = SleepGate()
    let model = makeModel(provider, gate: gate)

    model.query = "Nothing Like It"
    await eventually { gate.waitingCount == 1 }
    gate.open()
    await eventually { model.state == .noResults }
}

@MainActor @Test func emptyQueryIsIdle() {
    let model = makeModel(RecordingProvider(), gate: SleepGate())
    #expect(model.state == .idle)
    model.query = "   "
    #expect(model.state == .idle)
}

@MainActor @Test func marksResultsAlreadyInTheCatalog() {
    let model = makeModel(RecordingProvider(), gate: SleepGate(), catalogKeys: ["tmdb:7", "isbn:9780000000002"])

    #expect(model.isInCatalog(result("Sample Movie", tmdb: 7)))
    #expect(!model.isInCatalog(result("Other Movie", tmdb: 8)))
    #expect(model.isInCatalog(result("Sample Book", isbn: "9780000000002")))
}

@MainActor @Test func catalogKeysComeFromTheItemsOnlineIDs() {
    let show = CatalogItem(section: .tvShows, title: "Sample Show")
    show.tmdbID = 3
    show.tvmazeID = 4
    let game = CatalogItem(section: .videogames, title: "Example Game")
    game.igdbID = 5
    let book = CatalogItem(section: .books, title: "Sample Book")
    book.isbn = "9780000000002"
    let unlinked = CatalogItem(section: .movies, title: "Sample Movie")

    #expect(AddSearchModel.catalogKeys(of: [show, game, book, unlinked])
        == ["tmdb:3", "tvmaze:4", "igdb:5", "isbn:9780000000002"])
}

@MainActor @Test func scannedISBNLooksUpImmediately() async {
    let found = [result("Sample Book", isbn: "9780000000002")]
    let provider = RecordingProvider(["9780000000002": .success(found)])
    let gate = SleepGate()
    let model = makeModel(provider, gate: gate, section: .books)

    model.scanned(isbn: "9780000000002")
    #expect(model.state == .searching)
    await eventually { model.state == .results(found) }
    #expect(provider.lookups == ["9780000000002"])
    #expect(provider.queries.isEmpty)
    #expect(gate.startedCount == 0)
    #expect(model.query == "9780000000002")
}

@Test func theScannerTakesOnlyABooksEAN() {
    #expect(ISBNScannerView.isbn(in: "9780000000002") == "9780000000002")
    #expect(ISBNScannerView.isbn(in: "9790000000001") == "9790000000001")
    #expect(ISBNScannerView.isbn(in: "4006381333931") == nil)
    #expect(ISBNScannerView.isbn(in: "978000000000") == nil)
    #expect(ISBNScannerView.isbn(in: "978000000000X") == nil)
}

@MainActor @Test func aChangeOfOnlySpacesDoesNotSearchAgain() async {
    let found = [result("Sample Movie", tmdb: 1)]
    let provider = RecordingProvider(["Sample": .success(found)])
    let gate = SleepGate()
    let model = makeModel(provider, gate: gate)

    model.query = "Sample"
    await eventually { gate.waitingCount == 1 }
    gate.open()
    await eventually { model.state == .results(found) }

    model.query = "Sample "
    model.query = " Sample "
    #expect(model.query == " Sample ")
    #expect(model.state == .results(found))
    try? await Task.sleep(for: .milliseconds(50))
    #expect(gate.startedCount == 1)
    #expect(provider.queries == ["Sample"])
}

@Test func scanningIsRefusedWithAReasonWhenItCannotWork() {
    #expect(ISBNScannerView.gate(isSupported: false, authorization: .authorized, isAvailable: true)
        == .refused("Scanning isn't available on this device."))
    // A device without the scanner is refused before the camera is asked for.
    #expect(ISBNScannerView.gate(isSupported: false, authorization: .notDetermined, isAvailable: false)
        == .refused("Scanning isn't available on this device."))
    for denied in [AVAuthorizationStatus.denied, .restricted] {
        #expect(ISBNScannerView.gate(isSupported: true, authorization: denied, isAvailable: false)
            == .refused(ISBNScannerView.cameraUnavailableMessage))
    }
    #expect(ISBNScannerView.gate(isSupported: true, authorization: .authorized, isAvailable: false)
        == .refused(ISBNScannerView.cameraUnavailableMessage))
    #expect(ISBNScannerView.gate(isSupported: true, authorization: .authorized, isAvailable: true) == .open)
}

@Test func aFirstScanAsksForTheCameraWhateverTheScannerSaysBefore() {
    // Before the answer the scanner can report itself unavailable: the prompt must still come.
    #expect(ISBNScannerView.gate(isSupported: true, authorization: .notDetermined, isAvailable: false)
        == .askForAccess)
    #expect(ISBNScannerView.gate(isSupported: true, authorization: .notDetermined, isAvailable: true)
        == .askForAccess)
}
