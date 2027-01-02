import Foundation

/// When an item comes out, as its screen shows it (§1.2): only an Upcoming item shows more than
/// its year.
enum ReleaseText {
    static func text(for item: CatalogItem, today: ReleaseDay) -> String {
        guard item.status == .upcoming else { return item.year.displayText }
        guard let day = item.releaseDay else {
            if case .year = item.year { return item.year.displayText }
            return ItemYear.tba.displayText
        }
        // Empty once the day has passed and the release check has not run yet.
        let countdown = day.countdown(from: today)
        return countdown.isEmpty ? day.displayText : "\(day.displayText) · \(countdown)"
    }
}
