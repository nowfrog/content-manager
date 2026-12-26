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

    /// Does nothing if the import is running or over.
    func start() {
        guard !started else { return }
        started = true
        longJob.begin(inBackground: true)
        // A task of its own: the screen going away does not cancel it.
        Task {
            defer { longJob.end() }
            do {
                result = .success(try await makeImporter().run(reader, mode: mode) { self.fraction = $0 })
            } catch {
                result = .failure(error)
            }
        }
    }
}
