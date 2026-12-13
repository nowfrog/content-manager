import SwiftUI
import SwiftData

struct HomeView: View {
    /// One fetch for the whole catalog; counts and search results are derived in memory.
    @Query private var items: [CatalogItem]
    @State private var searchText = ""

    private var counts: [String: Int] {
        items.reduce(into: [:]) { $0[$1.sectionRaw, default: 0] += 1 }
    }

    var body: some View {
        Group {
            if searchText.isEmpty {
                library
            } else {
                GlobalSearchResults(items: items, query: searchText)
            }
        }
        .navigationTitle("Content Manager")
        .navigationBarTitleDisplayMode(.large)
        .searchable(text: $searchText,
                    placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Search All Items")
    }

    private var library: some View {
        let counts = counts
        return List {
            Section("Library") {
                ForEach(CatalogSection.allCases) { section in
                    NavigationLink {
                        SectionPlaceholderView(section: section)
                    } label: {
                        LabeledContent {
                            Text(verbatim: String(counts[section.rawValue, default: 0]))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("home.count.\(section.rawValue)")
                        } label: {
                            Label(section.title, systemImage: section.systemImage)
                        }
                    }
                    .accessibilityIdentifier("home.section.\(section.rawValue)")
                }
            }
            Section {
                NavigationLink {
                    SettingsView()
                } label: {
                    Label("Settings", systemImage: "gearshape")
                }
                .accessibilityIdentifier("home.settings")
            }
        }
        .listStyle(.insetGrouped)
    }
}
