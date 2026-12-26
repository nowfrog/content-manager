/// What a grid shows: the items of one or two sections, optionally only those with one value
/// of a dimension. The preset is fixed by the way the grid was opened, unlike the user's filters.
struct CatalogScope: Hashable {
    let sections: [CatalogSection]
    /// The section that sorting, filtering and adding belong to.
    let primary: CatalogSection
    let title: String
    let presetDimension: FilterDimension?
    let preset: CatalogFilter.Selection?

    init(sections: [CatalogSection], primary: CatalogSection, title: String,
         presetDimension: FilterDimension? = nil, preset: CatalogFilter.Selection? = nil) {
        self.sections = sections
        self.primary = primary
        self.title = title
        self.presetDimension = presetDimension
        self.preset = preset
    }

    /// Every item of a section.
    init(section: CatalogSection) {
        self.init(sections: [section], primary: section, title: section.title)
    }

    /// The items of a section with one status.
    init(section: CatalogSection, status: ItemStatus) {
        self.init(sections: [section], primary: section, title: status.title, presetDimension: .status,
                  preset: CatalogFilter.Selection(key: status.rawValue, display: status.title))
    }

    /// The status every item of the grid has, when it was opened by one.
    var presetStatus: ItemStatus? {
        presetDimension == .status ? preset.flatMap { ItemStatus(rawValue: $0.key) } : nil
    }

    func matches(_ item: CatalogItem) -> Bool {
        sections.contains(item.section) && !presetFilter.apply([item]).isEmpty
    }

    /// The matching items, in the order given.
    func apply(_ items: [CatalogItem]) -> [CatalogItem] {
        presetFilter.apply(items.filter { sections.contains($0.section) })
    }

    private var presetFilter: CatalogFilter {
        var filter = CatalogFilter()
        if let presetDimension, let preset { filter.selections[presetDimension] = preset }
        return filter
    }
}
