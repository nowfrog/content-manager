import SwiftData
import SwiftUI

/// The way from a section page into the values of one of its filters.
struct FilterBrowse: Hashable {
    let section: CatalogSection
    let dimension: FilterDimension
}

/// The values a filter of a section page has, with the number of items of each. Its rows push a
/// `CatalogScope`; the Library's stack declares the grid they lead to.
struct FilterValuesView: View {
    let section: CatalogSection
    let dimension: FilterDimension

    /// Oldest first: a value takes the spelling that was added first.
    @Query private var items: [CatalogItem]
    @State private var query = ""

    init(section: CatalogSection, dimension: FilterDimension) {
        self.section = section
        self.dimension = dimension
        let sections = section.browseSections.map(\.rawValue)
        _items = Query(filter: #Predicate<CatalogItem> { sections.contains($0.sectionRaw) },
                       sort: \CatalogItem.dateAdded)
    }

    var body: some View {
        let title = section.browseTitle(for: dimension)
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let values = CatalogFilter.values(for: dimension, in: items)
            .filter { needle.isEmpty || $0.display.localizedStandardContains(needle) }
        List(Array(values.enumerated()), id: \.element.key) { index, value in
            NavigationLink(value: scope(of: value)) {
                LabeledContent {
                    Text(value.count, format: .number)
                } label: {
                    if dimension == .field(.platform) && !value.key.isEmpty {
                        HStack(spacing: 12) {
                            PlatformIcon(stored: value.display)
                                .foregroundStyle(section.accentColor)
                                .frame(width: 56)
                            Text(value.display)
                        }
                    } else {
                        Text(value.display)
                    }
                }
            }
            .accessibilityLabel(value.display)
            .accessibilityValue("\(value.count)")
            .accessibilityIdentifier("filtervalue.\(index)")
        }
        .listStyle(.plain)
        .overlay {
            if values.isEmpty {
                if needle.isEmpty {
                    ContentUnavailableView("No Values", systemImage: "line.3.horizontal.decrease")
                } else {
                    ContentUnavailableView.search(text: query)
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query,
                    placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Search \(title)")
    }

    private func scope(of value: FilterValue) -> CatalogScope {
        CatalogScope(sections: section.browseSections, primary: section, title: value.display,
                     presetDimension: dimension,
                     preset: CatalogFilter.Selection(key: value.key, display: value.display))
    }
}
