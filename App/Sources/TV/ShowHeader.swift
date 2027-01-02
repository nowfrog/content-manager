import Foundation

/// The two lines under the title of a TV show (§4.2).
enum ShowHeader {
    /// Year, runtime, the show's status and network, as far as they are known:
    /// `"2025 · 50 min · Running · Example Network"`.
    static func infoLine(for show: CatalogItem) -> String {
        var parts: [String] = []
        if case .year = show.year { parts.append(show.year.displayText) }
        if let runtime = show.tvRuntime { parts.append("\(runtime) min") }
        parts += [show.tvShowStatus, show.tvNetwork].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.joined(separator: " · ")
    }

    /// `"Next: S02E01 · in 76 days"` or `"Next: S02E01 · TBA"`; nil with no next episode announced.
    static func nextPill(for show: CatalogItem, today: ReleaseDay) -> String? {
        let progress = ShowProgress(show: show, today: today)
        guard progress.nextUpcoming != nil else { return nil }
        return "Next: \(progress.upcomingText(today: today))"
    }
}
