/// One block of a grid: a header, or none, and the items under it.
struct GridGroup: Identifiable {
    let id: String
    let title: String?
    let items: [CatalogItem]
}

/// How a grid splits its items under headers.
enum GridGrouping: Equatable {
    case alphabetical
    /// One group per status, in the order given.
    case byStatus([ItemStatus])
    /// One group per year, newest first, then "TBA", then "Unassigned".
    case byYear

    static func forScope(_ scope: CatalogScope) -> GridGrouping {
        if scope.presetDimension == .year { return .byYear }
        guard scope.preset == nil else { return .alphabetical }
        return switch scope.primary {
        case .books, .comics, .mangas: .byStatus([.beingRead, .read, .unread, .upcoming])
        case .movies, .tvShows, .videogames: .alphabetical
        }
    }

    /// The groups that have items, each sorted A to Z.
    func groups(_ items: [CatalogItem]) -> [GridGroup] {
        let titled: [(title: String?, items: [CatalogItem])]
        switch self {
        case .alphabetical:
            titled = [(nil, items)]
        case .byStatus(let statuses):
            let byStatus = Dictionary(grouping: items, by: \.status)
            titled = statuses.map { ($0.title, byStatus[$0] ?? []) }
        case .byYear:
            // `ItemYear` ranks TBA and none after every year, so they cannot just be reversed.
            let byYear = Dictionary(grouping: items, by: \.year)
            let years = byYear.keys
                .compactMap { year -> Int? in if case .year(let number) = year { number } else { nil } }
                .sorted(by: >)
            titled = (years.map { ItemYear.year($0) } + [.tba, ItemYear.none]).map { year in
                (year == ItemYear.none ? CatalogFilter.unassigned : year.displayText, byYear[year] ?? [])
            }
        }
        return titled
            .filter { !$0.items.isEmpty }
            .map { GridGroup(id: $0.title ?? "", title: $0.title,
                             items: CatalogSort.title.sorted($0.items, ascending: true)) }
    }
}
