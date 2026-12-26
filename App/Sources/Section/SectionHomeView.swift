import SwiftData
import SwiftUI

/// A section's own page: the way into all of its items, or those with one status.
struct SectionHomeView: View {
    let section: CatalogSection

    @Query private var items: [CatalogItem]
    @State private var showsEditor = false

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
            ItemEditorView(mode: .add(section))
        }
    }

    private func row(_ title: String, systemImage: String, tint: Color, count: Int,
                     scope: CatalogScope) -> some View {
        NavigationLink {
            SectionView(scope: scope)
        } label: {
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
