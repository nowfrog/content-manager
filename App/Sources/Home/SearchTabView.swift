import SwiftUI
import SwiftData

/// The Search tab: one search across every section of the catalog.
struct SearchTabView: View {
    @Query private var items: [CatalogItem]
    @State private var query = ""

    var body: some View {
        Group {
            if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                ContentUnavailableView("Search Your Catalog",
                                       systemImage: "magnifyingglass",
                                       description: Text("Find any book, comic, manga, movie, show or game."))
            } else {
                GlobalSearchResults(items: items, query: query)
            }
        }
        .navigationTitle("Search")
        .navigationBarTitleDisplayMode(.large)
        .searchable(text: $query,
                    placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Search All Items")
    }
}

/// Catalog-wide search results, grouped by section in `CatalogSection.allCases` order.
/// Matching is case- and diacritic-insensitive (`localizedStandardContains`) on the title.
struct GlobalSearchResults: View {
    let items: [CatalogItem]
    let query: String

    private var groups: [(section: CatalogSection, items: [CatalogItem])] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return [] }
        let matches = items.filter { $0.title.localizedStandardContains(needle) }
        let bySection = Dictionary(grouping: matches, by: \.sectionRaw)
        return CatalogSection.allCases.compactMap { section in
            guard let found = bySection[section.rawValue], !found.isEmpty else { return nil }
            let sorted = found.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            return (section, sorted)
        }
    }

    var body: some View {
        let groups = groups
        if groups.isEmpty {
            ContentUnavailableView.search(text: query)
        } else {
            List {
                ForEach(groups, id: \.section) { group in
                    Section(group.section.title) {
                        ForEach(group.items) { item in
                            NavigationLink {
                                // Temporary destination until ItemDetailView exists.
                                Text(item.title)
                                    .navigationTitle(item.title)
                                    .navigationBarTitleDisplayMode(.inline)
                            } label: {
                                LabeledContent {
                                    Text(item.year.displayText)
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                } label: {
                                    Text(item.title)
                                }
                            }
                            .accessibilityIdentifier("search.result.\(item.id.uuidString)")
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
        }
    }
}
