import SwiftUI
import Testing
import UIKit
@testable import ContentManager

@MainActor
struct FieldIconTests {
    @Test func filterIconsPerDimension() {
        let expected: [ManualField: String] = [
            .series: "folder", .authors: "person", .language: "character.book.closed",
            .directors: "movieclapper", .actors: "person", .platform: "gamecontroller", .region: "flag",
            .volume: "number",
        ]
        for field in ManualField.allCases {
            #expect(field.systemImage == expected[field], "\(field)")
            #expect(FilterDimension.field(field).systemImage == field.systemImage, "\(field)")
        }
        #expect(FilterDimension.year.systemImage == "calendar")

        let rows: [CatalogSection: [String]] = [
            .books: ["folder", "person", "character.book.closed", "calendar"],
            .comics: ["folder", "person", "character.book.closed", "calendar"],
            .mangas: ["folder", "person", "character.book.closed", "calendar"],
            .movies: ["movieclapper", "person", "calendar"],
            .tvShows: ["movieclapper", "person", "calendar"],
            .videogames: ["gamecontroller", "flag", "calendar"],
        ]
        for section in CatalogSection.allCases {
            #expect(section.browseDimensions.map(\.systemImage) == rows[section], "\(section)")
        }
        // Every one of them is a symbol the system has.
        for dimension in [FilterDimension.status, .year] + ManualField.allCases.map({ .field($0) }) {
            #expect(UIImage(systemName: dimension.systemImage) != nil, "\(dimension.systemImage)")
        }
    }

    @Test func accentColorIsTileColorZero() {
        let expected: [CatalogSection: (Double, Double, Double)] = [
            .books: (242.0 / 255, 162.0 / 255, 58.0 / 255),
            .comics: (1, 0.30, 0.30),
            .mangas: (1, 0.42, 0.70),
            .movies: (224.0 / 255, 83.0 / 255, 63.0 / 255),
            .tvShows: (61.0 / 255, 123.0 / 255, 255.0 / 255),
            .videogames: (52.0 / 255, 199.0 / 255, 89.0 / 255),
        ]
        for section in CatalogSection.allCases {
            #expect(section.accentColor == section.tileColors.0, "\(section)")
            let resolved = section.accentColor.resolve(in: EnvironmentValues())
            guard let rgb = expected[section] else {
                Issue.record("no expected colour for \(section)")
                continue
            }
            #expect(abs(Double(resolved.red) - rgb.0) < 0.002, "\(section) red")
            #expect(abs(Double(resolved.green) - rgb.1) < 0.002, "\(section) green")
            #expect(abs(Double(resolved.blue) - rgb.2) < 0.002, "\(section) blue")
        }
    }
}
