import SwiftUI

/// A vivid gradient card for one catalog section: big symbol top-right, title bottom-left.
struct SectionTile: View {
    let section: CatalogSection

    private let cornerRadius: CGFloat = 28
    private let heightRatio: CGFloat = 0.62

    var body: some View {
        let colors = section.tileColors
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Color.clear
            .aspectRatio(1 / heightRatio, contentMode: .fit)
            .overlay {
                shape.fill(LinearGradient(colors: [colors.0, colors.1],
                                          startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .overlay(alignment: .topTrailing) {
                // Fixed symbol box so wide glyphs (tv, gamecontroller) never reach the title.
                Image(systemName: section.systemImage)
                    .resizable()
                    .symbolVariant(.fill)
                    .fontWeight(.semibold)
                    .scaledToFit()
                    .frame(width: 60, height: 44, alignment: .topTrailing)
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
                    .padding(.top, 14)
                    .padding(.trailing, 16)
                    .accessibilityHidden(true)
            }
            .overlay(alignment: .bottomLeading) {
                Text(section.title)
                    .font(.title3.bold())
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
                    .padding(.leading, 16)
                    .padding(.bottom, 14)
            }
            .overlay {
                shape.strokeBorder(.white.opacity(0.12), lineWidth: 1)
            }
            .clipShape(shape)
            .contentShape(shape)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(section.title)
    }
}
