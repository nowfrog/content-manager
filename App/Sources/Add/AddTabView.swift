import SwiftUI

/// The Add tab: pick the section, then add an item to it.
struct AddTabView: View {
    @State private var adding: CatalogSection?

    var body: some View {
        List {
            Section {
                ForEach(CatalogSection.allCases) { section in
                    Button {
                        adding = section
                    } label: {
                        Label {
                            Text(section.title).foregroundStyle(Color.primary)
                        } icon: {
                            Image(systemName: section.systemImage)
                                .symbolVariant(.fill)
                                .foregroundStyle(section.tileColors.0)
                        }
                    }
                    .tint(.primary)
                    .accessibilityIdentifier("add.section.\(section.rawValue)")
                }
            } footer: {
                Text("Choose where the new item goes.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Add")
        .navigationBarTitleDisplayMode(.large)
        .sheet(item: $adding) { section in
            // Placeholder until the item editor exists.
            NavigationStack {
                Text("Add \(section.title)")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .navigationTitle(section.title)
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
    }
}
