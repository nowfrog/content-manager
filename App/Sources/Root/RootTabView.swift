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

    var body: some View {
        TabView(selection: $selection) {
            Tab("Library", systemImage: "square.grid.2x2.fill", value: TabID.library) {
                NavigationStack { LibraryView() }
            }
            .accessibilityIdentifier("tab.library")
            Tab("Add", systemImage: "plus.circle.fill", value: TabID.add) {
                NavigationStack { AddTabView() }
            }
            .accessibilityIdentifier("tab.add")
            Tab("Search", systemImage: "magnifyingglass", value: TabID.search) {
                NavigationStack { SearchTabView() }
            }
            .accessibilityIdentifier("tab.search")
            Tab("Settings", systemImage: "gearshape", value: TabID.settings) {
                NavigationStack { SettingsView() }
            }
            .accessibilityIdentifier("tab.settings")
        }
    }
}
