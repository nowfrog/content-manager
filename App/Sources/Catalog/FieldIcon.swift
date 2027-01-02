import SwiftUI

extension CatalogSection {
    /// The colour of the section's filter and field icons: exactly that of its tile and of "All".
    var accentColor: Color { tileColors.0 }
}

extension ManualField {
    /// The icon of the field, the same on the section page and in an item's fields.
    var systemImage: String {
        switch self {
        case .series: "folder"
        case .authors: "person"
        case .volume: "number"
        case .language: "character.book.closed"
        case .directors: "movieclapper"
        case .actors: "person"
        case .platform: "gamecontroller"
        case .region: "flag"
        }
    }
}

extension FilterDimension {
    var systemImage: String {
        switch self {
        case .status: "checklist"
        case .year: "calendar"
        case .field(let field): field.systemImage
        }
    }
}

/// A row title with its icon in the section's colour.
struct FieldLabel: View {
    let title: String
    let systemImage: String
    let section: CatalogSection

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(section.accentColor)
                .accessibilityHidden(true)
        }
    }
}
