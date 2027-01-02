import Foundation
import Observation
import SwiftData

/// An opened export. A file picked outside the app stays readable for as long as this lives.
final class PickedArchive {
    let reader: ArchiveReader
    private let url: URL
    private let isScoped: Bool

    init(url: URL) throws {
        self.url = url
        isScoped = url.startAccessingSecurityScopedResource()
        do {
            reader = try ArchiveReader(url: url)
        } catch {
            if isScoped { url.stopAccessingSecurityScopedResource() }
            throw error
        }
    }

    deinit {
        if isScoped { url.stopAccessingSecurityScopedResource() }
    }
}

/// One import and the file it reads.
@MainActor
struct ImportJob: Identifiable {
    let id = UUID()
    let archive: PickedArchive
    let mode: ImportMode
    let runner: ImportRunner
}

/// The app's import, at most one at a time. It is held at the root of the app, so that no
/// screen going away can lose a running import.
@MainActor @Observable
final class ImportOwner {
    /// Nil unless an import is running or its result is still shown.
    var job: ImportJob? {
        didSet {
            guard job == nil, let oldValue, oldValue.mode == .replace,
                  case .success = oldValue.runner.result else { return }
            catalogReplaced = true
        }
    }
    @ObservationIgnored private var catalogReplaced = false
    /// Waited for before an import writes anything: the refresh must not write at the same time.
    @ObservationIgnored var willImport: @MainActor @Sendable () async -> Void = {}
    /// Called when an import has worked: what it wrote wants refreshing.
    @ObservationIgnored var didImport: @MainActor @Sendable () -> Void = {}

    /// Whether an import is writing the catalog; not once only its result is shown.
    var isImporting: Bool {
        guard let job else { return false }
        return job.runner.result == nil
    }
    #if DEBUG
    /// How many imports have really run, for tests to tell a second run.
    private(set) var runsStarted = 0
    #endif

    /// Takes on an import and starts it, so that it runs even if no screen ever shows it.
    /// False, and nothing happens, if there is one already.
    @discardableResult
    func begin(_ archive: PickedArchive, mode: ImportMode, container: ModelContainer,
               coverStore: CoverStore = .shared) -> Bool {
        guard job == nil else { return false }
        let runner = ImportRunner(reader: archive.reader, mode: mode) { [weak self] in
            #if DEBUG
            self?.runsStarted += 1
            #endif
            // A context of its own: a failed import rolls back nothing but itself.
            return CatalogImporter(context: ModelContext(container), coverStore: coverStore)
        }
        job = ImportJob(archive: archive, mode: mode, runner: runner)
        let didImport = didImport
        runner.start(after: willImport) { worked in
            if worked { didImport() }
        }
        return true
    }

    /// Whether a dismissed import replaced the catalog; true only once for each.
    func takeCatalogReplaced() -> Bool {
        defer { catalogReplaced = false }
        return catalogReplaced
    }
}
