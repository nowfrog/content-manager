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
    }

    private func column(_ sections: [CatalogSection]) -> some View {
        VStack(spacing: spacing) {
            ForEach(sections) { section in
                NavigationLink {
                    SectionPlaceholderView(section: section)
                } label: {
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
