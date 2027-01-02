import SwiftData
import SwiftUI

/// A section's own page: the way into all of its items, those with one status, or one value of
/// a filter. Its rows push values; the Library's stack declares the screens they lead to.
struct SectionHomeView: View {
    let section: CatalogSection

    @State private var showsEditor = false

    var body: some View {
        SectionHomeList(section: section)
            .navigationTitle(section.title)
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add to \(section.title)", systemImage: "plus") {
                        showsEditor = true
                    }
                    .accessibilityIdentifier("section.add")
                }
            }
            .sheet(isPresented: $showsEditor) {
                AddSearchView(section: section, status: nil)
            }
    }
}

/// The rows of a section page: the statuses with the number of items they lead to, then the filters.
private struct SectionHomeList: View {
    let section: CatalogSection

    @Query private var items: [CatalogItem]

    init(section: CatalogSection) {
        self.section = section
        let raw = section.rawValue
        _items = Query(filter: #Predicate<CatalogItem> { $0.sectionRaw == raw })
    }

    var body: some View {
        let counts = items.reduce(into: [ItemStatus: Int]()) { $0[$1.status, default: 0] += 1 }
        List {
            Section {
                row("All", systemImage: "tray.full", tint: section.accentColor, count: items.count,
                    value: CatalogScope(section: section))
                    .accessibilityIdentifier("sectionhome.all")
                ForEach(section.statuses, id: \.self) { status in
                    statusRow(status, count: counts[status, default: 0])
                        .accessibilityIdentifier("sectionhome.status.\(status.rawValue)")
                }
            }
            Section("Filters") {
                ForEach(section.browseDimensions, id: \.self) { dimension in
                    let title = section.browseTitle(for: dimension)
                    NavigationLink(value: FilterBrowse(section: section, dimension: dimension)) {
                        FieldLabel(title: title, systemImage: dimension.systemImage, section: section)
                    }
                    .accessibilityLabel(title)
                    .accessibilityIdentifier("sectionhome.filter.\(dimension.id)")
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    /// Watching TV shows has a screen of its own; the other statuses lead to a grid.
    @ViewBuilder
    private func statusRow(_ status: ItemStatus, count: Int) -> some View {
        if section == .tvShows && status == .watching {
            row(status.title, systemImage: status.systemImage, tint: status.color, count: count,
                value: WatchingDestination())
        } else {
            row(status.title, systemImage: status.systemImage, tint: status.color, count: count,
                value: CatalogScope(section: section, status: status))
        }
    }

    private func row(_ title: String, systemImage: String, tint: Color, count: Int,
                     value: some Hashable) -> some View {
        NavigationLink(value: value) {
            LabeledContent {
                Text(count, format: .number)
            } label: {
                Label {
                    Text(title)
                } icon: {
                    Image(systemName: systemImage).foregroundStyle(tint)
                }
            }
        }
        .accessibilityLabel(title)
        .accessibilityValue("\(count)")
    }
}
