import Foundation

/// A release year that may be unknown (`none`) or announced without a date (`tba`).
/// Order: years ascending, then `tba`, then `none`.
enum ItemYear: Equatable, Comparable, Sendable {
    case none
    case year(Int)
    case tba

    /// Parses user input. Returns nil when invalid; empty/whitespace is `.none`.
    static func parse(_ text: String) -> ItemYear? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return ItemYear.none }
        if t.caseInsensitiveCompare("tba") == .orderedSame { return .tba }
        guard t.count == 4, t.allSatisfy({ $0 >= "0" && $0 <= "9" }), let n = Int(t), n >= 1000 else {
            return nil
        }
        return .year(n)
    }

    var displayText: String {
        switch self {
        case .none: ""
        case .year(let y): String(y)
        case .tba: "TBA"
        }
    }

    private var rank: Int {
        switch self {
        case .year: 0
        case .tba: 1
        case .none: 2
        }
    }

    static func < (lhs: ItemYear, rhs: ItemYear) -> Bool {
        if case .year(let a) = lhs, case .year(let b) = rhs { return a < b }
        return lhs.rank < rhs.rank
    }
}
