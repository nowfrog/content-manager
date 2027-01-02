import Foundation

/// The Watching row of the TV Shows page pushes this.
struct WatchingDestination: Hashable {}

/// One show of the Watching screen.
struct WatchingRow: Identifiable {
    let show: CatalogItem
    let subtitle: String
    /// The title of `next`.
    let episodeTitle: String?
    /// The episode the ✓ marks watched; nil in Up to Date and for a show that is not linked.
    let next: TVEpisode?

    var id: UUID { show.id }
}

/// The two groups of the Watching screen (§4.3).
enum WatchingList {
    /// The Watching shows of `shows`, each in exactly one group. Up to Date is ordered by the next
    /// air day, then the shows with no date, then by title; To Watch by title, not-linked shows last.
    static func make(_ shows: [CatalogItem], today: ReleaseDay) -> (upToDate: [WatchingRow], toWatch: [WatchingRow]) {
        var upToDate: [(row: WatchingRow, airDay: ReleaseDay?)] = []
        var toWatch: [WatchingRow] = []
        var notLinked: [WatchingRow] = []
        for show in shows where show.section == .tvShows && show.status == .watching {
            let progress = ShowProgress(show: show, today: today)
            switch progress.group {
            case .upToDate:
                let row = WatchingRow(show: show, subtitle: progress.upcomingText(today: today),
                                      episodeTitle: nil, next: nil)
                upToDate.append((row, progress.nextUpcoming?.airDay))
            case .toWatch:
                let next = progress.nextToWatch
                toWatch.append(WatchingRow(show: show, subtitle: progress.toWatchText ?? "",
                                           episodeTitle: next.flatMap { $0.title.isEmpty ? nil : $0.title },
                                           next: next))
            case .notLinked:
                notLinked.append(WatchingRow(show: show, subtitle: "Not linked", episodeTitle: nil, next: nil))
            }
        }
        upToDate.sort { a, b in
            switch (a.airDay, b.airDay) {
            case let (x?, y?) where x != y: x < y
            case (_?, nil): true
            case (nil, _?): false
            default: titlePrecedes(a.row, b.row)
            }
        }
        toWatch.sort(by: titlePrecedes)
        notLinked.sort(by: titlePrecedes)
        return (upToDate.map(\.row), toWatch + notLinked)
    }

    /// As Finder compares titles; equal titles stay in a fixed order.
    private static func titlePrecedes(_ a: WatchingRow, _ b: WatchingRow) -> Bool {
        let order = a.show.title.localizedStandardCompare(b.show.title)
        return order == .orderedSame ? a.id.uuidString < b.id.uuidString : order == .orderedAscending
    }
}
