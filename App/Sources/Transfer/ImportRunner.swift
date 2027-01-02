import Observation

/// One import, run at most once. The screen that shows it only observes it, and can be rebuilt
/// at any time, as when the app leaves the foreground, without starting the import over.
@MainActor @Observable
final class ImportRunner {
    /// Goes up to 1 as the import proceeds.
    private(set) var fraction = 0.0
    /// Nil until the import is over.
    private(set) var result: Result<ImportSummary, any Error>?

    @ObservationIgnored private let reader: ArchiveReader
    @ObservationIgnored private let mode: ImportMode
    @ObservationIgnored private let makeImporter: () -> CatalogImporter
    @ObservationIgnored private var started = false
    @ObservationIgnored private let longJob = LongJob()

    init(reader: ArchiveReader, mode: ImportMode, makeImporter: @escaping () -> CatalogImporter) {
        self.reader = reader
        self.mode = mode
        self.makeImporter = makeImporter
    }

    /// Does nothing if the import is running or over. The import waits for `prepare`, and
    /// `finished` learns whether it worked.
    func start(after prepare: @escaping @MainActor @Sendable () async -> Void = {},
               finished: @escaping @MainActor @Sendable (_ worked: Bool) -> Void = { _ in }) {
        guard !started else { return }
        started = true
        longJob.begin(inBackground: true)
        // A task of its own: the screen going away does not cancel it.
        Task {
            defer { longJob.end() }
            await prepare()
            do {
                result = .success(try await makeImporter().run(reader, mode: mode) { self.fraction = $0 })
                finished(true)
            } catch {
                result = .failure(error)
                finished(false)
            }
        }
    }
}
