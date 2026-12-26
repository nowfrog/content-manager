import SwiftData
import SwiftUI

/// A section's own page: the way into all of its items, or those with one status.
struct SectionHomeView: View {
    let section: CatalogSection

    @State private var showsEditor = false

    var body: some View {
        SectionHomeList(section: section)
            .navigationTitle(section.title)
            .navigationBarTitleDisplayMode(.large)
            // Declared here, by a view without a query: a link that builds the grid itself, from
            // a view that has one, keeps the two queries updating each other and hangs the app.
            .navigationDestination(for: CatalogScope.self) { scope in
                SectionView(scope: scope)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add to \(section.title)", systemImage: "plus") {
                        showsEditor = true
                    }
                    .accessibilityIdentifier("section.add")
                }
            }
            .sheet(isPresented: $showsEditor) {
                ItemEditorView(mode: .add(section))
            }
    }
}

/// The rows of a section page, each with the number of items it leads to.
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
                row("All", systemImage: "tray.full", tint: section.tileColors.0, count: items.count,
                    scope: CatalogScope(section: section))
                    .accessibilityIdentifier("sectionhome.all")
                ForEach(section.statuses, id: \.self) { status in
                    row(status.title, systemImage: "circle.fill", tint: status.color,
                        count: counts[status, default: 0],
                        scope: CatalogScope(section: section, status: status))
                        .accessibilityIdentifier("sectionhome.status.\(status.rawValue)")
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private func row(_ title: String, systemImage: String, tint: Color, count: Int,
                     scope: CatalogScope) -> some View {
        NavigationLink(value: scope) {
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
