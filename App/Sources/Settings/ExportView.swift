import OSLog
import SwiftData
import SwiftUI

/// The Settings row that exports the catalog and offers the file to share.
struct ExportView: View {
    @State private var exporting = false

    var body: some View {
        Button("Export", systemImage: "square.and.arrow.up") { exporting = true }
            .accessibilityIdentifier("settings.export")
            .sheet(isPresented: $exporting) { ExportSheet() }
    }
}

/// Makes the file while showing the progress, then offers to share it.
private struct ExportSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var file: URL?
    @State private var missingCovers = 0
    @State private var started = false
    @State private var failed = false
    @State private var longJob = LongJob()

    private var isRunning: Bool { file == nil && !failed }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if let file {
                    // Not the file's name: it has the day in it, and the app shows years only.
                    Text("Export ready")
                        .font(.headline)
                    Text("Also saved in Files, in the Exports folder of Content Manager.")
                        .foregroundStyle(.secondary)
                    if missingCovers > 0 {
                        Text("Covers not exported: \(missingCovers) — see Settings › Issues")
                            .foregroundStyle(.yellow)
                            .accessibilityIdentifier("export.missingCovers")
                    }
                    ShareLink(item: file) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("export.share")
                } else if failed {
                    // Here rather than in an alert, which is lost if it comes as the sheet closes.
                    Text("Couldn't export the catalog.")
                        .font(.headline)
                } else {
                    ProgressView("Exporting…")
                }
            }
            .multilineTextAlignment(.center)
            .padding(32)
            .navigationTitle("Export")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .disabled(isRunning)
                }
            }
        }
        .presentationDetents([.medium])
        .interactiveDismissDisabled(isRunning)
        .task { await run() }
        .onDisappear { longJob.end() }
    }

    private func run() async {
        guard !started else { return }
        started = true
        longJob.begin()
        defer { longJob.end() }
        var missing = 0
        do {
            #if DEBUG
            // UI tests cannot make a real export fail.
            if ProcessInfo.processInfo.arguments.contains("-uiTestingExportFails") {
                throw CocoaError(.fileWriteOutOfSpace)
            }
            #endif
            let exporter = CatalogExporter { _ in missing += 1 }
            // A context of its own: it saves nothing but the export's issues.
            let url = try await exporter.export(context: ModelContext(modelContext.container),
                                                coverStore: .shared, to: CatalogExporter.exportsDirectory)
            missingCovers = missing
            file = url
        } catch {
            Logger(subsystem: "com.nowfrog.contentmanager", category: "transfer")
                .error("Could not export the catalog: \(String(describing: error), privacy: .public)")
            failed = true
        }
    }
}
