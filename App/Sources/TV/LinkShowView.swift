import SwiftData
import SwiftUI

/// Finds a show on TVmaze and links the catalog's show to it (§4.1).
struct LinkShowView: View {
    let show: CatalogItem

    private enum Phase {
        case idle, searching
        case results([SearchResult])
        case failed(String)
    }

    /// A new value starts a new search and cancels the one before.
    private struct Request: Equatable {
        var text: String
        var attempt = 0
    }

    @State private var request: Request
    @State private var phase = Phase.idle
    @State private var linking: Task<Void, Never>?
    /// Why the last link failed, shown over the results.
    @State private var failure: String?

    @Environment(OnlineServices.self) private var online
    @Environment(\.dismiss) private var dismiss

    init(show: CatalogItem) {
        self.show = show
        _request = State(initialValue: Request(text: show.title))
    }

    var body: some View {
        NavigationStack {
            // One view whatever the phase: a change of branch must not restart the search.
            ZStack {
                content
                    .disabled(linking != nil)
                if linking != nil {
                    ProgressView("Getting episodes…")
                        .padding(24)
                        .background(.regularMaterial, in: .rect(cornerRadius: 18))
                }
            }
            .navigationTitle("Link to TVmaze")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $request.text,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Search TVmaze")
            // The same text again: a retry.
            .onSubmit(of: .search) { request.attempt += 1 }
            .task(id: request) { await search() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .alert(failure ?? "", isPresented: Binding(
                get: { failure != nil }, set: { if !$0 { failure = nil } })
            ) {}
        }
        // Closing the sheet gives up on a link still being fetched, which then changes nothing.
        .onDisappear { linking?.cancel() }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .idle:
            Color.clear
        case .searching:
            ProgressView()
        case .results(let results) where results.isEmpty:
            ContentUnavailableView.search(text: request.text)
        case .results(let results):
            List(results) { result in
                Button { link(result) } label: { row(result) }
                    .accessibilityIdentifier("link.result.\(result.id)")
            }
        case .failed(let message):
            ContentUnavailableView(message, systemImage: "exclamationmark.triangle")
        }
    }

    private func row(_ result: SearchResult) -> some View {
        HStack {
            Text(result.title)
                .foregroundStyle(.primary)
            Spacer()
            Text(result.year.displayText)
                .foregroundStyle(.secondary)
        }
    }

    private func search() async {
        let text = request.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            phase = .idle
            return
        }
        phase = .searching
        // Waits for a pause in the typing.
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        // A cancelled task belongs to an old search: its reply and its error are both dropped.
        do throws(ProviderError) {
            let results = try await online.sources.tvmaze.searchShows(text)
            guard !Task.isCancelled else { return }
            phase = .results(results)
        } catch {
            guard !Task.isCancelled else { return }
            phase = .failed(error.message)
        }
    }

    private func link(_ result: SearchResult) {
        guard linking == nil, let id = result.ids.tvmaze else { return }
        // It can have been deleted from another tab while the sheet was open.
        guard let context = show.modelContext, !show.isDeleted else { return dismiss() }
        let sync = EpisodeSync(provider: online.sources.tvmaze, context: context, notifier: GatedNotifier.system)
        linking = Task {
            defer { linking = nil }
            do throws(ProviderError) {
                let linked = try await sync.link(show, to: id, today: AppDay.today())
                // A show deleted meanwhile has nothing left to report.
                if linked || show.isDeleted || show.modelContext == nil {
                    dismiss()
                } else {
                    failure = EpisodeSync.saveFailedDetail
                }
            } catch {
                if !Task.isCancelled { failure = error.message }
            }
        }
    }
}
