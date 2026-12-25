import SwiftData
import SwiftUI

/// The Settings row that opens the issues, with how many are open.
struct IssuesRow: View {
    @Query private var issues: [CatalogIssue]

    var body: some View {
        NavigationLink {
            IssuesView()
        } label: {
            Label("Issues", systemImage: "exclamationmark.triangle")
                .badge(Text(issues.isEmpty ? "None" : "\(issues.count)"))
        }
        .accessibilityIdentifier("settings.issues")
    }
}

/// The open issues, newest first. Dismissing one deletes it.
struct IssuesView: View {
    @Query(sort: \CatalogIssue.createdAt, order: .reverse) private var issues: [CatalogIssue]
    @Environment(\.modelContext) private var modelContext
    @State private var confirmsClear = false
    @State private var failure: String?

    var body: some View {
        List(issues) { issue in
            VStack(alignment: .leading, spacing: 4) {
                Text(issue.title)
                Text(issue.detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .swipeActions {
                Button("Dismiss", role: .destructive) { dismiss([issue]) }
            }
        }
        .overlay {
            if issues.isEmpty {
                ContentUnavailableView("No Issues", systemImage: "checkmark.circle")
            }
        }
        .navigationTitle("Issues")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !issues.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Clear All") { confirmsClear = true }
                        .accessibilityIdentifier("issues.clearAll")
                        // On the button that asks, so the question opens from it.
                        .confirmationDialog("Dismiss all issues?", isPresented: $confirmsClear,
                                            titleVisibility: .visible) {
                            Button("Dismiss All", role: .destructive) { dismiss(issues) }
                            Button("Cancel", role: .cancel) {}
                        }
                }
            }
        }
        .alert("Couldn't Dismiss", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } }),
               presenting: failure) { _ in
            Button("OK") {}
        } message: { Text($0) }
    }

    /// Deletes the issues and saves; if the save fails they all stay.
    private func dismiss(_ dismissed: [CatalogIssue]) {
        for issue in dismissed { modelContext.delete(issue) }
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            failure = error.localizedDescription
        }
    }
}
