import SwiftUI

/// Follows an import, covering the app so that nothing changes under it, and reports how it went.
struct ImportProgressView: View {
    let job: ImportJob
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
        .alert(outcome?.title ?? "", isPresented: Binding(get: { outcome != nil }, set: { _ in }),
               presenting: outcome) { _ in
            Button("OK") { dismiss() }
        } message: { Text($0.message) }
    }
}
