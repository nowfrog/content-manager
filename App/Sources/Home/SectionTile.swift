import SwiftUI
import UIKit

/// The illustration of a section tile: three SF Symbols layered over the section gradient (a large faint backdrop
/// cropped by the tile edge, the hero symbol, a small accent), in the manner of the Fitness and Shortcuts tiles.
struct SectionArt {
    let backdrop: String
    let hero: String
    let accent: String
    var backdropAngle: Double = -14
    var heroAngle: Double = -8
    var accentAngle: Double = 10

    static func art(for section: CatalogSection) -> SectionArt {
        switch section {
        case .books: SectionArt(backdrop: "books.vertical.fill", hero: "book.fill", accent: "bookmark.fill")
        case .comics: SectionArt(backdrop: "book.pages.fill", hero: "bubble.left.and.bubble.right.fill", accent: "bolt.fill")
        case .mangas: SectionArt(backdrop: "books.vertical.fill",
                                 hero: firstAvailableSymbol(["character.book.closed.fill.ja",
                                                             "character.book.closed.fill"]),
                                 accent: "sparkles")
        case .movies: SectionArt(backdrop: "film.stack", hero: "film", accent: "popcorn.fill", heroAngle: -12)
        case .tvShows: SectionArt(backdrop: "tv.inset.filled", hero: "tv", accent: "play.circle.fill", heroAngle: -6)
        case .videogames: SectionArt(backdrop: "gamecontroller", hero: "gamecontroller.fill", accent: "star.fill",
                                     heroAngle: -16)
        }
    }

    /// The first symbol name the system can draw (Japanese-script variants are not guaranteed).
    private static func firstAvailableSymbol(_ names: [String]) -> String {
        names.first { UIImage(systemName: $0) != nil } ?? names[names.count - 1]
    }
}

/// The symbols of a `SectionArt`, laid out in a box `height` tall on the trailing side of the tile.
struct SectionArtView: View {
    let art: SectionArt
    let height: CGFloat

    var body: some View {
        ZStack {
            Image(systemName: art.backdrop)
                .font(.system(size: height * 1.0, weight: .bold))
                .foregroundStyle(.white.opacity(0.12))
                .rotationEffect(.degrees(art.backdropAngle))
                .offset(x: height * 0.34, y: -height * 0.16)
            Image(systemName: art.hero)
                .font(.system(size: height * 0.46, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.white)
                .rotationEffect(.degrees(art.heroAngle))
                .shadow(color: .black.opacity(0.28), radius: height * 0.07, y: height * 0.04)
                .offset(x: -height * 0.02, y: -height * 0.1)
            Image(systemName: art.accent)
                .font(.system(size: height * 0.2, weight: .bold))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, .white.opacity(0.55))
                .rotationEffect(.degrees(art.accentAngle))
                .shadow(color: .black.opacity(0.22), radius: height * 0.04, y: height * 0.02)
                .offset(x: height * 0.3, y: height * 0.2)
        }
        .frame(width: height * 1.05, height: height)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .accessibilityHidden(true)
    }
}

/// A section tile of the Library: section gradient, illustration, a soft glow and sheen, title at the bottom.
struct SectionTile: View {
    let section: CatalogSection

    private let heightRatio: CGFloat = 0.62

    var body: some View {
        Color.clear
            .aspectRatio(1 / heightRatio, contentMode: .fit)
            .overlay {
                GeometryReader { geo in
                    face(height: geo.size.height)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(section.title)
    }

    private func face(height: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let tint = [section.tileColors.0, section.tileColors.1]
        return ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: tint, startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [.white.opacity(0.3), .clear], center: .topTrailing,
                           startRadius: 0, endRadius: height * 1.2)
            SectionArtView(art: .art(for: section), height: height)
            // Keeps the title legible over the art.
            LinearGradient(colors: [.black.opacity(0.28), .clear], startPoint: .bottom, endPoint: .center)
            Text(section.title)
                .font(.headline.weight(.bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
                .padding(.horizontal, 14)
                .padding(.bottom, 11)
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipShape(shape)
        .overlay {
            // Sheen on the top edge and a hairline rim: the tile reads as a lit object, not a flat swatch.
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.06)],
                                              startPoint: .top, endPoint: .bottom), lineWidth: 0.75)
        }
        .shadow(color: tint[1].opacity(0.28), radius: 12, y: 6)
    }
}
