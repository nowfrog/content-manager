import SwiftData
import SwiftUI

/// One section of the catalog: a three-column grid of covers with sorting and title search.
struct SectionView: View {
    let section: CatalogSection

    @Query private var items: [CatalogItem]
    @AppStorage private var sortRaw: String
    @AppStorage private var ascending: Bool
    @State private var query = ""

    private let columns = Array(repeating: GridItem(.flexible()), count: 3)

    init(section: CatalogSection) {
        self.section = section
        let raw = section.rawValue
        _items = Query(filter: #Predicate<CatalogItem> { $0.sectionRaw == raw })
        _sortRaw = AppStorage(wrappedValue: CatalogSort.title.rawValue, "sort.\(raw)")
        _ascending = AppStorage(wrappedValue: true, "sort.\(raw).ascending")
    }

    private var sort: CatalogSort { CatalogSort(rawValue: sortRaw) ?? .title }

    /// Sorted in memory: a `SortDescriptor` cannot express the TBA/no-year order.
    private var visibleItems: [CatalogItem] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = needle.isEmpty ? items : items.filter { $0.title.localizedStandardContains(needle) }
        return sort.sorted(matches, ascending: ascending)
    }

    var body: some View {
        content
            .navigationTitle(section.title)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Search \(section.title)")
            .toolbar { toolbar }
    }

    @ViewBuilder
    private var content: some View {
        let visible = visibleItems
        if items.isEmpty {
            ContentUnavailableView("No \(section.title) Yet",
                                   systemImage: section.systemImage,
                                   description: Text("Tap + to add one."))
                .accessibilityIdentifier("section.empty")
        } else if visible.isEmpty {
            ContentUnavailableView.search(text: query)
        } else {
            grid(visible)
        }
    }

    private func grid(_ items: [CatalogItem]) -> some View {
        ScrollView {
            LazyVGrid(columns: columns) {
                ForEach(items) { item in
                    NavigationLink {
                        // Temporary destination until ItemDetailView exists.
                        Text(item.title)
                            .navigationTitle(item.title)
                            .navigationBarTitleDisplayMode(.inline)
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

            Button("Filter", systemImage: "line.3.horizontal.decrease") {
                // Filtering arrives with the filter sheet.
            }
            .accessibilityIdentifier("section.filter")

            Button("Add to \(section.title)", systemImage: "plus") {
                // Adding arrives with the add form.
            }
            .accessibilityIdentifier("section.add")
        }
    }
}
