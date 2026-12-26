import SwiftUI

/// An item's cover in a grid. A view of its own, so that it follows the item's changes.
struct GridCover: View {
    let item: CatalogItem

    var body: some View {
        CoverImage(fileName: item.coverFileName, title: item.title,
                   subtitle: item.coverSubtitle, thumbnail: true)
            .clipShape(.rect(cornerRadius: 8, style: .continuous))
    }
}
