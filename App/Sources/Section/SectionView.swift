import SwiftData
import SwiftUI

/// The items of a scope: a three-column grid of covers with sorting, filters and title search.
struct SectionView: View {
    let scope: CatalogScope

    /// Every item of the scope's sections, before its preset.
    @Query private var items: [CatalogItem]
    @AppStorage private var sortRaw: String
    @AppStorage private var ascending: Bool
    @State private var query = ""
    @State private var filter = CatalogFilter()
    @State private var showsFilters = false
    @State private var showsEditor = false
    @State private var openItem: CatalogItem?

    init(scope: CatalogScope) {
        self.scope = scope
        let sections = scope.sections.map(\.rawValue)
        _items = Query(filter: #Predicate<CatalogItem> { sections.contains($0.sectionRaw) })
        let raw = scope.primary.rawValue
        _sortRaw = AppStorage(wrappedValue: CatalogSort.title.rawValue, "sort.\(raw)")
        _ascending = AppStorage(wrappedValue: true, "sort.\(raw).ascending")
    }

    private var sort: CatalogSort { CatalogSort(rawValue: sortRaw) ?? .title }

    private var section: CatalogSection { scope.primary }

    private var searchedItems: [CatalogItem] { Self.search(scope.apply(items), for: query) }

    fileprivate static func search(_ items: [CatalogItem], for query: String) -> [CatalogItem] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return needle.isEmpty ? items : items.filter { $0.title.localizedStandardContains(needle) }
    }

    /// Oldest first: filter values take the spelling that was added first.
    private func byDateAdded(_ items: [CatalogItem]) -> [CatalogItem] {
        CatalogSort.dateAdded.sorted(items, ascending: true)
    }

    var body: some View {
        content
            .safeAreaBar(edge: .top) {
                if !filter.selections.isEmpty { activeFilters }
            }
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
            .sheet(isPresented: $showsFilters) {
                FiltersView(section: section, items: byDateAdded(searchedItems), filter: $filter)
            }
            .sheet(isPresented: $showsEditor) {
                ItemEditorView(mode: .add(section, status: scope.presetStatus))
            }
    }

    private var content: some View {
        SectionResults(scope: scope, items: items, query: query, filter: filter, sort: sort,
                       ascending: ascending) { openItem = $0 }
            .equatable()
    }

    /// The picked values as capsules; tapping one removes it.
    private var activeFilters: some View {
        ScrollView(.horizontal) {
            HStack {
                ForEach(FilterDimension.all(for: section), id: \.self) { dimension in
                    if let selection = filter.selections[dimension] {
                        let text = "\(dimension.title): \(selection.display)"
                        let status = dimension == .status ? ItemStatus(rawValue: selection.key) : nil
                        Button {
                            filter.selections[dimension] = nil
                        } label: {
                            Label {
                                HStack(spacing: 6) {
                                    if let status { StatusDot(status: status) }
                                    Text(text)
                                }
                            } icon: {
                                Image(systemName: "xmark")
                            }
                            .labelStyle(TrailingIconLabelStyle())
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)
                        .accessibilityLabel("Remove filter \(text)")
                        .accessibilityIdentifier("filter.active.\(dimension.id)")
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 4)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Menu {
                Picker("Sort By", selection: $sortRaw) {
                    ForEach(CatalogSort.allCases, id: \.rawValue) { option in
                        Text(option.title).tag(option.rawValue)
                    }
                }
                Picker("Order", selection: $ascending) {
                    Text("Ascending").tag(true)
                    Text("Descending").tag(false)
                }
            } label: {
                Label("Sort", systemImage: "arrow.up.arrow.down")
            }
            .accessibilityIdentifier("section.sort")

            Button("Filter", systemImage: filter.selections.isEmpty
                   ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill") {
                showsFilters = true
            }
            .accessibilityIdentifier("section.filter")

            Button("Add to \(section.title)", systemImage: "plus") {
                showsEditor = true
            }
            .accessibilityIdentifier("section.add")
        }
    }
}

/// The items that match the search and the filters, in order. Searching, filtering and sorting
/// a large section is slow, so this is a view of its own: it is evaluated again only when its
/// inputs differ (`==`) or a value it read from an item changes, not when the screen around it
/// changes, as when an item is opened. `onOpen` is left out of `==`.
private struct SectionResults: View, @MainActor Equatable {
    let scope: CatalogScope
    let items: [CatalogItem]
    let query: String
    let filter: CatalogFilter
    let sort: CatalogSort
    let ascending: Bool
    let onOpen: (CatalogItem) -> Void

    private let columns = Array(repeating: GridItem(.flexible()), count: 3)

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.scope == rhs.scope && lhs.query == rhs.query && lhs.filter == rhs.filter && lhs.sort == rhs.sort
            && lhs.ascending == rhs.ascending && lhs.items.elementsEqual(rhs.items, by: ===)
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
        // Sorted in memory: a `SortDescriptor` cannot express the TBA/no-year order.
        let visible = sort.sorted(filter.apply(SectionView.search(scoped, for: query)), ascending: ascending)
        if visible.isEmpty && filter.selections.isEmpty {
            ContentUnavailableView.search(text: query)
        } else if visible.isEmpty {
            ContentUnavailableView("No Matches",
                                   systemImage: "line.3.horizontal.decrease",
                                   description: Text("Remove a filter to see more."))
        } else {
            grid(visible)
        }
    }

    private func grid(_ items: [CatalogItem]) -> some View {
        ScrollView {
            LazyVGrid(columns: columns) {
                ForEach(items) { item in
                    Button {
                        onOpen(item)
                    } label: {
                        GridCover(item: item)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("grid.item.\(item.id.uuidString)")
                }
            }
            .padding()
        }
    }
}

/// An item's cover in the grid. A view of its own, so that it follows the item's changes.
private struct GridCover: View {
    let item: CatalogItem

    var body: some View {
        CoverImage(fileName: item.coverFileName, title: item.title,
                   subtitle: item.coverSubtitle, thumbnail: true)
            .clipShape(.rect(cornerRadius: 8, style: .continuous))
    }
}

/// Title first, icon after: the removal mark of an active filter.
private struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.title
            configuration.icon.foregroundStyle(.secondary).imageScale(.small)
        }
    }
}
