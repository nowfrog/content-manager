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
        // Outside the results: the screen must stay when an edit takes its row away.
        .navigationDestination(for: CatalogItem.self) { item in
            ItemDetailView(item: item)
        }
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

    private let columns = Array(repeating: GridItem(.flexible()), count: 3)

    var body: some View {
        let groups = groups
        if groups.isEmpty {
            ContentUnavailableView.search(text: query)
        } else {
            ScrollView {
                // One grid, not a grid per section: every cell stays lazy.
                LazyVGrid(columns: columns) {
                    ForEach(groups, id: \.section) { group in
                        Section {
                            ForEach(group.items) { item in
                                NavigationLink(value: item) {
                                    GridCover(item: item)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("search.result.\(item.id.uuidString)")
                            }
                        } header: {
                            header(group.section, count: group.items.count)
                        }
                    }
                }
                .padding()
            }
        }
    }

    private func header(_ section: CatalogSection, count: Int) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(section.title)
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Text("\(count)")
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("search.count.\(section.rawValue)")
        }
        .padding(.top, 8)
    }
}
