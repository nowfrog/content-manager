/// Whether a list of values shows the "Unassigned" one: a setting per section and list.
enum UnassignedVisibility {
    static func key(section: CatalogSection, dimension: FilterDimension) -> String {
        "unassigned.\(section.rawValue).\(dimension.id)"
    }
}
