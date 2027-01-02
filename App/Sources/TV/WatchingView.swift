import SwiftData
import SwiftUI

/// The Watching shows of TV Shows (§4.3): those with every aired episode watched, with the date
/// of what comes next, and those with an episode to watch, which can be ticked from here.
struct WatchingView: View {
    @Query private var shows: [CatalogItem]
    @State private var openItem: CatalogItem?
    @State private var showsEditor = false
    @State private var errorMessage: String?

    init() {
        let raw = CatalogSection.tvShows.rawValue
        _shows = Query(filter: #Predicate<CatalogItem> { $0.sectionRaw == raw })
    }

    var body: some View {
        content
            .navigationTitle("Watching")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add to \(CatalogSection.tvShows.title)", systemImage: "plus") {
                        showsEditor = true
                    }
                    .accessibilityIdentifier("section.add")
                }
            }
            .sheet(isPresented: $showsEditor) {
                ItemEditorView(mode: .add(.tvShows, status: .watching))
            }
            // Not a link in the row: the screen must stay when a change takes its row away.
            .navigationDestination(item: $openItem) { item in
                ItemDetailView(item: item)
            }
            .alert(errorMessage ?? "", isPresented: Binding(
                get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
            ) {}
    }

    @ViewBuilder
    private var content: some View {
        let lists = WatchingList.make(shows, today: AppDay.today())
        if lists.upToDate.isEmpty && lists.toWatch.isEmpty {
            ContentUnavailableView("No Items",
                                   systemImage: CatalogSection.tvShows.systemImage,
                                   description: Text("Nothing is marked Watching."))
                .accessibilityIdentifier("section.empty")
        } else {
            List {
                group("UP TO DATE", lists.upToDate)
                group("TO WATCH", lists.toWatch)
            }
            .listStyle(.insetGrouped)
        }
    }

    @ViewBuilder
    private func group(_ title: String, _ rows: [WatchingRow]) -> some View {
        if !rows.isEmpty {
            Section {
                ForEach(rows) { row in
                    WatchingRowView(row: row) {
                        openItem = row.show
                    } onCheck: { episode in
                        markWatched(episode)
                    }
                }
            } header: {
                Text(verbatim: title).textCase(nil)
            }
        }
    }

    /// Saves the tick on its own: a failed save rolls the whole context back.
    private func markWatched(_ episode: TVEpisode) {
        guard let context = episode.modelContext else { return }
        ShowTicks.setWatched(episode, true, today: AppDay.today())
        do {
            try context.save()
        } catch {
            context.rollback()
            errorMessage = "Couldn't save changes."
        }
    }
}

/// A small cover, the title and where the user is; the ✓ when there is an episode to watch.
private struct WatchingRowView: View {
    let row: WatchingRow
    let onOpen: () -> Void
    let onCheck: (TVEpisode) -> Void

    var body: some View {
        // Two buttons side by side, each with its own style, so that a tap reaches only one.
        HStack(spacing: 12) {
            Button(action: onOpen) {
                HStack(spacing: 12) {
                    // No text on the placeholder: it does not fit at this size.
                    CoverImage(fileName: row.show.coverFileName, title: "", subtitle: "", thumbnail: true)
                        .frame(width: 44)
                        .clipShape(.rect(cornerRadius: 6, style: .continuous))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.show.title)
                            .font(.headline)
                        Text(row.subtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        if let episodeTitle = row.episodeTitle {
                            Text(episodeTitle)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("watching.row.\(row.id.uuidString)")

            if let next = row.next {
                Button {
                    onCheck(next)
                } label: {
                    Image(systemName: "checkmark.circle")
                        .font(.title2)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Mark \(row.show.title) \(next.code.text) watched")
                .accessibilityIdentifier("watching.check.\(row.id.uuidString)")
            }
        }
    }
}
