import SwiftData
import SwiftUI

/// The items of a scope: a three-column grid of covers, grouped under headers, with title search.
struct SectionView: View {
    let scope: CatalogScope

    /// Every item of the scope's sections, before its preset.
    @Query private var items: [CatalogItem]
    @State private var query = ""
    @State private var showsEditor = false
    @State private var openItem: CatalogItem?

    init(scope: CatalogScope) {
        self.scope = scope
        let sections = scope.sections.map(\.rawValue)
        _items = Query(filter: #Predicate<CatalogItem> { sections.contains($0.sectionRaw) })
    }

    private var section: CatalogSection { scope.primary }

    fileprivate static func search(_ items: [CatalogItem], for query: String) -> [CatalogItem] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return needle.isEmpty ? items : items.filter { $0.title.localizedStandardContains(needle) }
    }

    var body: some View {
        content
            .navigationTitle(scope.title)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Search \(scope.title)")
            .toolbar { toolbar }
            // Not a link in the grid cell: the screen must stay when an edit takes its cell away.
            .navigationDestination(item: $openItem) { item in
                ItemDetailView(item: item)
            }
            .sheet(isPresented: $showsEditor) {
                AddSearchView(section: section, status: scope.presetStatus)
            }
    }

    private var content: some View {
        SectionResults(scope: scope, items: items, query: query) { openItem = $0 }
            .equatable()
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button("Add to \(section.title)", systemImage: "plus") {
                showsEditor = true
            }
            .accessibilityIdentifier("section.add")
        }
    }
}

/// The items that match the search, grouped and in order. Searching, grouping and sorting
/// a large section is slow, so this is a view of its own: it is evaluated again only when its
/// inputs differ (`==`) or a value it read from an item changes, not when the screen around it
/// changes, as when an item is opened. `onOpen` is left out of `==`.
private struct SectionResults: View, @MainActor Equatable {
    let scope: CatalogScope
    let items: [CatalogItem]
    let query: String
    let onOpen: (CatalogItem) -> Void

    private let columns = Array(repeating: GridItem(.flexible()), count: 3)

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.scope == rhs.scope && lhs.query == rhs.query && lhs.items.elementsEqual(rhs.items, by: ===)
    }

    @ViewBuilder
    var body: some View {
        // Here rather than in the screen's body: it follows each item's changes.
        let scoped = scope.apply(items)
        if scoped.isEmpty {
            empty
        } else {
            results(of: scoped)
        }
    }

    private var empty: some View {
        Group {
            if scope.preset == nil {
                ContentUnavailableView("No \(scope.title) Yet",
                                       systemImage: scope.primary.systemImage,
                                       description: Text("Tap + to add one."))
            } else {
                ContentUnavailableView("No Items",
                                       systemImage: scope.primary.systemImage,
                                       description: Text(scope.presetStatus == nil
                                           ? "Nothing is listed under \(scope.title)."
                                           : "Nothing is marked \(scope.title)."))
            }
        }
        .accessibilityIdentifier("section.empty")
    }

    @ViewBuilder
    private func results(of scoped: [CatalogItem]) -> some View {
        // Grouped and sorted in memory: a `SortDescriptor` can express neither.
        let groups = GridGrouping.forScope(scope).groups(SectionView.search(scoped, for: query))
        if groups.isEmpty {
            ContentUnavailableView.search(text: query)
        } else {
            grid(groups)
        }
    }

    private func grid(_ groups: [GridGroup]) -> some View {
        ScrollView {
            LazyVGrid(columns: columns) {
                ForEach(groups) { group in
                    Section {
                        ForEach(group.items) { item in
                            Button {
                                onOpen(item)
                            } label: {
                                GridCover(item: item)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("grid.item.\(item.id.uuidString)")
                        }
                    } header: {
                        if let title = group.title { header(title) }
                    }
                }
            }
            .padding()
        }
        .accessibilityIdentifier("section.grid")
    }

    private func header(_ title: String) -> some View {
        Text(title)
            .font(.title3.bold())
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("grid.header.\(title)")
    }
}
