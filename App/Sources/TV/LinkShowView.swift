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
    @State private var saveFailed = false

    @Environment(OnlineServices.self) private var online
    @Environment(\.dismiss) private var dismiss

    init(show: CatalogItem) {
        self.show = show
        _request = State(initialValue: Request(text: show.title))
    }

    var body: some View {
        NavigationStack {
            content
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
                .alert(EpisodeSync.saveFailedDetail, isPresented: $saveFailed) {}
        }
        // Closing the sheet gives up on a link still being fetched, which then changes nothing.
        .onDisappear { linking?.cancel() }
    }

    @ViewBuilder
    private var content: some View {
        if linking != nil {
            ProgressView("Getting episodes…")
        } else {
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
                try await sync.link(show, to: id, today: AppDay.today())
            } catch {
                if !Task.isCancelled { phase = .failed(error.message) }
                return
            }
            // `link` returns normally when it could not save: it leaves an issue instead.
            if hasSaveFailure(in: context) {
                saveFailed = true
            } else {
                dismiss()
            }
        }
    }

    private func hasSaveFailure(in context: ModelContext) -> Bool {
        let itemID: UUID? = show.id
        let kind = "online"
        let detail = EpisodeSync.saveFailedDetail
        let issues = FetchDescriptor<CatalogIssue>(predicate: #Predicate {
            $0.kind == kind && $0.itemID == itemID && $0.detail == detail
        })
        // If even this cannot be read, storage is failing.
        return (try? context.fetchCount(issues)) != 0
    }
}
