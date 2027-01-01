import Foundation

/// A season and episode number, written `"S01E18"`. Orders by season, then number.
struct EpisodeCode: Hashable, Comparable, Sendable {
    let season: Int
    let number: Int

    init(season: Int, number: Int) {
        self.season = season
        self.number = number
    }

    /// Parses `"S01E18"`, case-insensitively; `"s1e2"` is fine too.
    init?(_ text: String) {
        let upper = text.trimmingCharacters(in: .whitespaces).uppercased()
        guard upper.hasPrefix("S"), let e = upper.firstIndex(of: "E") else { return nil }
        let seasonText = upper[upper.index(after: upper.startIndex)..<e]
        let numberText = upper[upper.index(after: e)...]
        guard Self.isDigits(seasonText), Self.isDigits(numberText),
              let season = Int(seasonText), let number = Int(numberText) else { return nil }
        self.init(season: season, number: number)
    }

    /// Zero-padded to 2 digits: `"S01E05"`, `"S01E100"`.
    var text: String {
        String(format: "S%02dE%02d", season, number)
    }

    static func < (lhs: EpisodeCode, rhs: EpisodeCode) -> Bool {
        (lhs.season, lhs.number) < (rhs.season, rhs.number)
    }

    private static func isDigits(_ text: Substring) -> Bool {
        !text.isEmpty && text.count <= 6 && text.allSatisfy { $0.isASCII && $0.isNumber }
    }
}
