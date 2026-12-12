import SwiftUI

struct SectionPlaceholderView: View {
    let section: CatalogSection

    var body: some View {
        ContentUnavailableView(
            "No items yet",
            systemImage: section.systemImage,
            description: Text("Items you add to \(section.title) will appear here.")
        )
        .accessibilityIdentifier("section.placeholder")
        .navigationTitle(section.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
