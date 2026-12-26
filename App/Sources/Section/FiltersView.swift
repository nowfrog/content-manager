import SwiftUI

/// The filter sheet: the section's dimensions, each leading to its values with counts.
struct FiltersView: View {
    let section: CatalogSection
    /// The items to count, oldest first so the first-seen spelling is stable.
    let items: [CatalogItem]
    @Binding var filter: CatalogFilter

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(FilterDimension.all(for: section), id: \.self) { dimension in
                NavigationLink(dimension.title, value: dimension)
                    .accessibilityIdentifier("filter.dimension.\(dimension.id)")
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { closeButton }
            .navigationDestination(for: FilterDimension.self) { dimension in
                FilterValuesView(dimension: dimension, values: values(for: dimension)) { value in
                    filter.select(value, for: dimension)
                    dismiss()
                }
                .toolbar { closeButton }
            }
        }
    }

    /// Counted within the other active filters, so a count is what picking the value shows.
    private func values(for dimension: FilterDimension) -> [FilterValue] {
        var others = filter
        others.selections[dimension] = nil
        return CatalogFilter.values(for: dimension, in: others.apply(items))
    }

    /// `dismiss` is the sheet's here, so this closes it from a value list too.
    private var closeButton: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button(role: .close) {
                dismiss()
            }
            .accessibilityIdentifier("filter.done")
        }
    }
}

private struct FilterValuesView: View {
    let dimension: FilterDimension
    let values: [FilterValue]
    let pick: (FilterValue) -> Void

    @State private var query = ""

    private var visibleValues: [FilterValue] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return needle.isEmpty ? values : values.filter { $0.display.localizedStandardContains(needle) }
    }

    var body: some View {
        List(visibleValues, id: \.key) { value in
            Button {
                pick(value)
            } label: {
                LabeledContent {
                    Text(value.count, format: .number)
                        .foregroundStyle(Color.secondary)
                } label: {
                    if let status = value.status(in: dimension) {
                        Label {
                            Text(value.display)
                        } icon: {
                            StatusDot(status: status)
                        }
                        .foregroundStyle(Color.primary)
                    } else {
                        Text(value.display)
                            .foregroundStyle(Color.primary)
                    }
                }
            }
            .accessibilityLabel(value.display)
            .accessibilityValue("\(value.count)")
            .accessibilityIdentifier("filter.value.\(dimension.id).\(value.display)")
        }
        .listStyle(.insetGrouped)
        .overlay {
            if visibleValues.isEmpty {
                if query.isEmpty {
                    ContentUnavailableView("No Values", systemImage: "line.3.horizontal.decrease")
                } else {
                    ContentUnavailableView.search(text: query)
                }
            }
        }
        .navigationTitle(dimension.title)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query,
                    placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Search \(dimension.title)")
    }
}

/// A status's color, beside its name.
struct StatusDot: View {
    let status: ItemStatus

    var body: some View {
        Image(systemName: "circle.fill")
            .imageScale(.small)
            .foregroundStyle(status.color)
            .accessibilityHidden(true)
    }
}
