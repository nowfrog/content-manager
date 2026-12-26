import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// The Settings row that imports an export: pick the file, choose Replace or Merge, follow
/// the progress, read the result.
struct ImportView: View {
    @State private var picking = false
    @State private var picked: PickedArchive?
    @State private var choosing = false
    @State private var job: ImportJob?
    @State private var failure: String?
    @State private var replaced = false
    @Environment(\.catalogReplaced) private var catalogReplaced
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        Button("Import", systemImage: "square.and.arrow.down") { start() }
            .accessibilityIdentifier("settings.import")
            .fileImporter(isPresented: $picking, allowedContentTypes: [.zip]) { open($0) }
            .confirmationDialog("Import", isPresented: $choosing, titleVisibility: .visible,
                                presenting: picked) { archive in
                Button("Replace Catalog", role: .destructive) { run(archive, mode: .replace) }
                Button("Merge") { run(archive, mode: .merge) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("This deletes every item now in the catalog and replaces it with the file's contents.")
            }
            // The job holds the file from here on.
            .onChange(of: choosing) { if !choosing { picked = nil } }
            // The other tabs start over only once the cover is gone: doing it under the result
            // alert takes the alert away.
            .fullScreenCover(item: $job, onDismiss: {
                if replaced { catalogReplaced() }
                replaced = false
            }) { job in
                ImportProgressView(job: job) { replaced = true }
            }
            .alert("Import Failed", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } }),
                   presenting: failure) { _ in
                Button("OK") {}
            } message: { Text($0) }
    }

    private func start() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-uiTestingImportFixture") {
            open(Result { try ImportFixture.write() })
            return
        }
        #endif
        picking = true
    }

    private func run(_ archive: PickedArchive, mode: ImportMode) {
        job = ImportJob(archive: archive, mode: mode, container: modelContext.container)
    }

    /// Reads the file at once, so that one that cannot be imported is refused before any question.
    private func open(_ result: Result<URL, any Error>) {
        do {
            picked = try PickedArchive(url: result.get())
            choosing = true
        } catch {
            failure = error.localizedDescription
        }
    }
}

/// An opened export. A file picked outside the app stays readable for as long as this lives.
private final class PickedArchive {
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

/// One import and the file it reads. The runner lives here, not in the progress screen's state,
/// so that rebuilding the screen cannot start a second import.
@MainActor
private struct ImportJob: Identifiable {
    let id = UUID()
    let archive: PickedArchive
    let mode: ImportMode
    let runner: ImportRunner

    init(archive: PickedArchive, mode: ImportMode, container: ModelContainer) {
        self.archive = archive
        self.mode = mode
        runner = ImportRunner(reader: archive.reader, mode: mode) {
            // A context of its own: a failed import rolls back nothing but itself.
            CatalogImporter(context: ModelContext(container), coverStore: .shared)
        }
    }
}

/// Follows an import, covering the app so that nothing changes under it, and reports how it went.
private struct ImportProgressView: View {
    let job: ImportJob
    /// Called when the catalog has been replaced.
    let onReplace: () -> Void
    @Environment(\.dismiss) private var dismiss

    private struct Outcome {
        let title: String
        let message: String
    }

    private var outcome: Outcome? {
        switch job.runner.result {
        case .success(let summary): Outcome(title: summary.title, message: summary.message)
        case .failure(let error): Outcome(title: "Import Failed", message: error.localizedDescription)
        case nil: nil
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            ProgressView(value: job.runner.fraction) { Text("Importing…") }
            Text("\(Int(job.runner.fraction * 100))%")
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("import.progress")
        }
        .padding(40)
        .task { job.runner.start() }
        // `initial`: the import may have ended while this screen was being rebuilt.
        .onChange(of: job.runner.result != nil, initial: true) {
            if job.mode == .replace, case .success = job.runner.result { onReplace() }
        }
        .alert(outcome?.title ?? "", isPresented: Binding(get: { outcome != nil }, set: { _ in }),
               presenting: outcome) { _ in
            Button("OK") { dismiss() }
        } message: { Text($0.message) }
    }
}
