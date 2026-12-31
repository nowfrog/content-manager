import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// The Settings row that imports an export: pick the file, choose Replace or Merge, and hand
/// it to the app's `ImportOwner`.
struct ImportView: View {
    @State private var picking = false
    @State private var picked: PickedArchive?
    @State private var choosing = false
    @State private var failure: String?
    @Environment(ImportOwner.self) private var importOwner
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        Button("Import", systemImage: "square.and.arrow.down") { start() }
            .accessibilityIdentifier("settings.import")
            #if DEBUG
            // How UI tests tell that an import ran once.
            .accessibilityValue("\(importOwner.runsStarted)")
            #endif
            .disabled(importOwner.job != nil)
            .fileImporter(isPresented: $picking, allowedContentTypes: [.zip]) { open($0) }
            .confirmationDialog("Import", isPresented: $choosing, titleVisibility: .visible,
                                presenting: picked) { archive in
                Button("Replace Catalog", role: .destructive) { run(archive, mode: .replace) }
                Button("Merge") { run(archive, mode: .merge) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("This deletes every item now in the catalog and replaces it with the file's contents.")
            }
            // The import holds the file from here on.
            .onChange(of: choosing) { if !choosing { picked = nil } }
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
        importOwner.begin(archive, mode: mode, container: modelContext.container)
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
