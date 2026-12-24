import SwiftUI

/// The app's root: a system `TabView` (Liquid Glass tab bar on iOS 26) with four tabs.
/// Search is an ordinary third tab — `role: .search` would detach it to the trailing end.
/// SwiftUI has no API for an identifier on the tab item itself; UI tests find tabs by label.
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
            Tab("Add", systemImage: "plus.circle.fill", value: TabID.add) {
                NavigationStack { AddTabView() }
            }
            Tab("Search", systemImage: "magnifyingglass", value: TabID.search) {
                NavigationStack { SearchTabView() }
            }
            Tab("Settings", systemImage: "gearshape", value: TabID.settings) {
                NavigationStack { SettingsView() }
            }
        }
    }
}
