import SwiftUI

struct HomeView: View {
    var body: some View {
        List {
            Section {
                ForEach(CatalogSection.allCases) { section in
                    NavigationLink {
                        SectionPlaceholderView(section: section)
                    } label: {
                        Label(section.title, systemImage: section.systemImage)
                    }
                    .accessibilityIdentifier("home.section.\(section.rawValue)")
                }
            }
            Section {
                NavigationLink {
                    Text("Settings") // temporary; replaced in Task 3
                        .navigationTitle("Settings")
                } label: {
                    Label("Settings", systemImage: "gearshape")
                }
                .accessibilityIdentifier("home.settings")
            }
        }
        .navigationTitle("Content Manager")
        .navigationBarTitleDisplayMode(.large)
    }
}
