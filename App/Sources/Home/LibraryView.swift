import SwiftUI

/// The Library tab: a large "Content" title over two columns of section tiles —
/// reading sections on the left, watching/playing sections on the right.
struct LibraryView: View {
    static let leftColumn: [CatalogSection] = [.books, .comics, .mangas]
    static let rightColumn: [CatalogSection] = [.movies, .tvShows, .videogames]

    private let spacing: CGFloat = 16

    var body: some View {
        ScrollView {
            HStack(alignment: .top, spacing: spacing) {
                column(Self.leftColumn)
                column(Self.rightColumn)
            }
            .padding(.horizontal)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .navigationTitle("Content")
        .navigationBarTitleDisplayMode(.large)
        // Every destination of the Library's stack is declared here, at its root, which has no
        // query. A link that builds its screen itself, from a section page that has one, hangs the
        // app; a destination declared on a pushed screen does not keep the grid up.
        .navigationDestination(for: CatalogSection.self) { section in
            SectionHomeView(section: section)
        }
        .navigationDestination(for: FilterBrowse.self) { browse in
            FilterValuesView(section: browse.section, dimension: browse.dimension)
        }
        .navigationDestination(for: CatalogScope.self) { scope in
            SectionView(scope: scope)
        }
    }

    private func column(_ sections: [CatalogSection]) -> some View {
        VStack(spacing: spacing) {
            ForEach(sections) { section in
                NavigationLink(value: section) {
                    SectionTile(section: section)
                }
                .buttonStyle(TilePressStyle())
                .accessibilityIdentifier("home.section.\(section.rawValue)")
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// Gentle scale-down while pressed, like system cards.
private struct TilePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}
