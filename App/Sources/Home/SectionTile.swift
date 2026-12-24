import SwiftUI
import UIKit

/// A vivid gradient card for one catalog section: a large tilted white symbol with a small
/// accent badge on the right, a faint oversized watermark of the symbol, and the title bottom-left.
struct SectionTile: View {
    let section: CatalogSection

    private let cornerRadius: CGFloat = 28
    private let heightRatio: CGFloat = 0.62
    private let titleInset: CGFloat = 18
    private let badgeSize: CGFloat = 30

    var body: some View {
        let colors = section.tileColors
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Color.clear
            .aspectRatio(1 / heightRatio, contentMode: .fit)
            .overlay {
                GeometryReader { geo in
                    artwork(size: geo.size)
                }
            }
            .background {
                ZStack {
                    LinearGradient(colors: [colors.0, colors.1],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    // Soft lighter sheen from the top-left corner.
                    LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0)],
                                   startPoint: .topLeading, endPoint: .center)
                }
            }
            .overlay { shape.strokeBorder(.white.opacity(0.14), lineWidth: 1) }
            .clipShape(shape)
            .contentShape(shape)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(section.title)
    }

    private func artwork(size: CGSize) -> some View {
        let w = size.width, h = size.height
        // Main symbol box: right half, upper-middle, so its bottom stays above the title row.
        let mainBox = CGSize(width: w * 0.42, height: h * 0.52)
        let mainCenter = CGPoint(x: w * 0.71, y: h * 0.10 + mainBox.height / 2)
        return ZStack(alignment: .topLeading) {
            // Watermark: huge faint copy bleeding off the right and bottom edges.
            symbol(section.tileSymbol)
                .frame(width: h * 1.25, height: h * 1.25)
                .rotationEffect(.degrees(12))
                .foregroundStyle(.white.opacity(0.10))
                .position(x: w * 0.86, y: h * 0.78)

            symbol(section.tileSymbol)
                .fontWeight(.semibold)
                .frame(width: mainBox.width, height: mainBox.height)
                .rotationEffect(.degrees(-8))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
                .position(mainCenter)

            symbol(section.tileBadgeSymbol)
                .fontWeight(.bold)
                .frame(width: badgeSize, height: badgeSize)
                .rotationEffect(.degrees(-8))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.3), radius: 3, y: 2)
                .position(x: w - 14 - badgeSize / 2, y: h - 18 - badgeSize / 2)

            // Title: bottom-left, kept clear of the badge column; long titles scale down.
            Text(section.title)
                .font(.title2.bold())
                .fontDesign(.rounded)
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
                .frame(width: w - titleInset - badgeSize - 14 - 8, alignment: .leading)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .padding(.leading, titleInset)
                .padding(.bottom, titleInset)
        }
        .frame(width: w, height: h)
        .accessibilityHidden(true)
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .resizable()
            .scaledToFit()
    }
}

extension CatalogSection {
    /// Large symbol drawn on the Library tile (`systemImage` stays for list rows).
    var tileSymbol: String {
        switch self {
        case .books: "book.fill"
        case .comics: "bubble.left.fill"
        case .mangas: Self.firstAvailableSymbol(["character.book.closed.fill.ja",
                                                  "character.book.closed.ja.fill",
                                                  "character.book.closed.fill"])
        case .movies: "film.fill"
        case .tvShows: "tv.fill"
        case .videogames: "gamecontroller.fill"
        }
    }

    /// Small accent symbol at the tile's bottom-right corner.
    var tileBadgeSymbol: String {
        switch self {
        case .books: "bookmark.fill"
        case .comics: "bolt.fill"
        case .mangas: "sparkles"
        case .movies: "popcorn.fill"
        case .tvShows: "play.circle.fill"
        case .videogames: "star.fill"
        }
    }

    /// The first symbol name the system can draw (Japanese-script variants are not guaranteed).
    static func firstAvailableSymbol(_ names: [String]) -> String {
        names.first { UIImage(systemName: $0) != nil } ?? names[names.count - 1]
    }
}
