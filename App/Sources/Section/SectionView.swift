import SwiftData
import SwiftUI

/// One section of the catalog: a three-column grid of covers with sorting, filters and title search.
struct SectionView: View {
    let section: CatalogSection

    @Query private var items: [CatalogItem]
    @AppStorage private var sortRaw: String
    @AppStorage private var ascending: Bool
    @State private var query = ""
    @State private var filter = CatalogFilter()
    @State private var showsFilters = false
    @State private var showsEditor = false
    @State private var openItem: CatalogItem?

    private let columns = Array(repeating: GridItem(.flexible()), count: 3)

    init(section: CatalogSection) {
        self.section = section
        let raw = section.rawValue
        _items = Query(filter: #Predicate<CatalogItem> { $0.sectionRaw == raw })
        _sortRaw = AppStorage(wrappedValue: CatalogSort.title.rawValue, "sort.\(raw)")
        _ascending = AppStorage(wrappedValue: true, "sort.\(raw).ascending")
    }

    private var sort: CatalogSort { CatalogSort(rawValue: sortRaw) ?? .title }

    private var searchedItems: [CatalogItem] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return needle.isEmpty ? items : items.filter { $0.title.localizedStandardContains(needle) }
    }

    /// Sorted in memory: a `SortDescriptor` cannot express the TBA/no-year order.
    private var visibleItems: [CatalogItem] {
        sort.sorted(filter.apply(searchedItems), ascending: ascending)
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
            .navigationTitle(section.title)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Search \(section.title)")
            .toolbar { toolbar }
            // Not a link in the grid cell: the screen must stay when an edit takes its cell away.
            .navigationDestination(item: $openItem) { item in
                ItemDetailView(item: item)
            }
            .sheet(isPresented: $showsFilters) {
                FiltersView(section: section, items: byDateAdded(searchedItems), filter: $filter)
            }
            .sheet(isPresented: $showsEditor) {
                ItemEditorView(mode: .add(section))
            }
    }

    @ViewBuilder
    private var content: some View {
        let visible = visibleItems
        if items.isEmpty {
            ContentUnavailableView("No \(section.title) Yet",
                                   systemImage: section.systemImage,
                                   description: Text("Tap + to add one."))
                .accessibilityIdentifier("section.empty")
        } else if visible.isEmpty && filter.selections.isEmpty {
            ContentUnavailableView.search(text: query)
        } else if visible.isEmpty {
            ContentUnavailableView("No Matches",
                                   systemImage: "line.3.horizontal.decrease",
                                   description: Text("Remove a filter to see more."))
        } else {
            grid(visible)
        }
    }

    /// The picked values as capsules; tapping one removes it.
    private var activeFilters: some View {
        ScrollView(.horizontal) {
            HStack {
                ForEach(FilterDimension.all(for: section), id: \.self) { dimension in
                    if let selection = filter.selections[dimension] {
                        let text = "\(dimension.title): \(selection.display)"
                        Button {
                            filter.selections[dimension] = nil
                        } label: {
                            Label(text, systemImage: "xmark")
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

    private func grid(_ items: [CatalogItem]) -> some View {
        ScrollView {
            LazyVGrid(columns: columns) {
                ForEach(items) { item in
                    Button {
                        openItem = item
                    } label: {
                        CoverImage(fileName: item.coverFileName, title: item.title,
                                   subtitle: item.coverSubtitle, thumbnail: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("grid.item.\(item.id.uuidString)")
                }
            }
            .padding()
        }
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

/// Title first, icon after: the removal mark of an active filter.
private struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.title
            configuration.icon.foregroundStyle(.secondary).imageScale(.small)
        }
    }
}
