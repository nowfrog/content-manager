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

    var body: some View {
        Button("Import", systemImage: "square.and.arrow.down") { start() }
            .accessibilityIdentifier("settings.import")
            .fileImporter(isPresented: $picking, allowedContentTypes: [.zip]) { open($0) }
            .confirmationDialog("Import", isPresented: $choosing, titleVisibility: .visible,
                                presenting: picked) { archive in
                Button("Replace Catalog", role: .destructive) { job = ImportJob(archive: archive, mode: .replace) }
                Button("Merge") { job = ImportJob(archive: archive, mode: .merge) }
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

private struct ImportJob: Identifiable {
    let id = UUID()
    let archive: PickedArchive
    let mode: ImportMode
}

/// Runs an import, covering the app so that nothing changes under it, and reports how it went.
private struct ImportProgressView: View {
    let job: ImportJob
    /// Called when the catalog has been replaced.
    let onReplace: () -> Void
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var fraction = 0.0
    @State private var started = false
    @State private var outcome: Outcome?

    private struct Outcome {
        let title: String
        let message: String
    }

    var body: some View {
        VStack(spacing: 12) {
            ProgressView(value: fraction) { Text("Importing…") }
            Text("\(Int(fraction * 100))%")
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("import.progress")
        }
        .padding(40)
        .task { await run() }
        .alert(outcome?.title ?? "", isPresented: Binding(get: { outcome != nil }, set: { _ in }),
               presenting: outcome) { _ in
            Button("OK") { dismiss() }
        } message: { Text($0.message) }
    }

    private func run() async {
        guard !started else { return }
        started = true
        // A context of its own: a failed import rolls back nothing but itself.
        let importer = CatalogImporter(context: ModelContext(modelContext.container), coverStore: .shared)
        do {
            let summary = try await importer.run(job.archive.reader, mode: job.mode) { fraction = $0 }
            if job.mode == .replace { onReplace() }
            var lines: [String] = []
            if summary.duplicatesSkipped > 0 { lines.append("\(summary.duplicatesSkipped) duplicates skipped") }
            if summary.issues > 0 { lines.append("\(summary.issues) issues — see Settings › Issues") }
            outcome = Outcome(title: "Imported \(summary.added) items", message: lines.joined(separator: "\n"))
        } catch {
            outcome = Outcome(title: "Import Failed", message: error.localizedDescription)
        }
    }
}
