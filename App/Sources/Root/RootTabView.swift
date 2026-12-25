import SwiftUI

/// The app's root: a system `TabView` (Liquid Glass tab bar on iOS 26) with four tabs.
/// Search is an ordinary third tab — `role: .search` would detach it to the trailing end.
/// Each `Tab` gets `accessibilityIdentifier("tab.<name>")` on the tab itself (not its content).
/// Observed on the iOS 26 simulator in CI: the identifier does not reach the tab bar button
/// XCUITest sees, so UI tests find tabs by their label.
struct RootTabView: View {
    enum TabID: String, Hashable {
        case library, add, search, settings
    }

    @State private var selection: TabID = .library
    /// Changes when the whole catalog is replaced, to start the browsing tabs over.
    @State private var generation = 0

    var body: some View {
        TabView(selection: $selection) {
            Tab("Library", systemImage: "square.grid.2x2.fill", value: TabID.library) {
                NavigationStack { LibraryView() }.id(generation)
            }
            .accessibilityIdentifier("tab.library")
            Tab("Add", systemImage: "plus.circle.fill", value: TabID.add) {
                NavigationStack { AddTabView() }.id(generation)
            }
            .accessibilityIdentifier("tab.add")
            Tab("Search", systemImage: "magnifyingglass", value: TabID.search) {
                NavigationStack { SearchTabView() }.id(generation)
            }
            .accessibilityIdentifier("tab.search")
            Tab("Settings", systemImage: "gearshape", value: TabID.settings) {
                NavigationStack { SettingsView() }
            }
            .accessibilityIdentifier("tab.settings")
        }
        .environment(\.catalogReplaced) { generation += 1 }
    }
}

extension EnvironmentValues {
    /// Call after deleting items from another context: screens left open on them do not
    /// notice, so the tabs that show items go back to their first screen.
    @Entry var catalogReplaced: @MainActor () -> Void = {}
}
