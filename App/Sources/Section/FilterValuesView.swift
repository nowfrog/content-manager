import SwiftData
import SwiftUI

extension FilterValue: Identifiable {
    var id: String { key }
}

/// The way from a section page into the values of one of its filters.
struct FilterBrowse: Hashable {
    let section: CatalogSection
    let dimension: FilterDimension
}

/// The values a filter of a section page has, with the number of items of each. Its rows push a
/// `CatalogScope`; the Library's stack declares the grid they lead to. In Edit mode the names can
/// be renamed and deleted, and "Unassigned" shown or hidden.
struct FilterValuesView: View {
    let section: CatalogSection
    let dimension: FilterDimension

    /// Oldest first: a value takes the spelling that was added first.
    @Query private var items: [CatalogItem]
    @Environment(\.modelContext) private var context
    @AppStorage private var showsUnassigned: Bool
    @State private var query = ""
    @State private var editMode = EditMode.inactive
    @State private var showsUnassignedSetting = false
    @State private var renamed: FilterValue?
    @State private var errorMessage: String?
    /// A rename that could not be saved: told once its sheet is gone, as an alert asked for while
    /// the sheet closes is never shown.
    @State private var renameFailed = false

    init(section: CatalogSection, dimension: FilterDimension) {
        self.section = section
        self.dimension = dimension
        let sections = section.browseSections.map(\.rawValue)
        _items = Query(filter: #Predicate<CatalogItem> { sections.contains($0.sectionRaw) },
                       sort: \CatalogItem.dateAdded)
        _showsUnassigned = AppStorage(wrappedValue: false,
                                      UnassignedVisibility.key(section: section, dimension: dimension))
    }

    var body: some View {
        let title = section.browseTitle(for: dimension)
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let isEditing = editMode.isEditing
        let all = CatalogFilter.values(for: dimension, in: items)
        let found = all.filter { needle.isEmpty || $0.display.localizedStandardContains(needle) }
        let named = found.filter { !$0.key.isEmpty }
        // In Edit mode the row is the way to its setting, so it is there whatever the items.
        let unassigned = found.first { $0.key.isEmpty }
        let listsUnassigned = isEditing
            ? needle.isEmpty || CatalogFilter.unassigned.localizedStandardContains(needle)
            : showsUnassigned && unassigned != nil
        List {
            if listsUnassigned {
                if isEditing {
                    unassignedSettingRow
                } else if let unassigned {
                    link(to: unassigned)
                        .accessibilityIdentifier("filtervalue.unassigned")
                }
            }
            ForEach(Array(named.enumerated()), id: \.element.key) { index, value in
                Group {
                    if !isEditing {
                        link(to: value)
                    } else if CatalogValueEditor.isEditable(dimension) {
                        Button {
                            renamed = value
                        } label: {
                            row(value)
                                .contentShape(Rectangle())
                        }
                        .foregroundStyle(.primary)
                        .accessibilityLabel(value.display)
                        .accessibilityValue("\(value.count)")
                    } else {
                        row(value)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(value.display)
                            .accessibilityValue("\(value.count)")
                    }
                }
                .accessibilityIdentifier("filtervalue.\(index)")
            }
            .onDelete(perform: isEditing && CatalogValueEditor.isEditable(dimension)
                      ? { offsets in delete(offsets.map { named[$0] }) }
                      : nil)
        }
        .listStyle(.plain)
        .environment(\.editMode, $editMode)
        .overlay {
            if named.isEmpty && !listsUnassigned {
                if needle.isEmpty {
                    ContentUnavailableView("No Values", systemImage: "line.3.horizontal.decrease")
                } else {
                    ContentUnavailableView.search(text: query)
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query,
                    placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Search \(title)")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if isEditing {
                    Button("Done", systemImage: "checkmark") {
                        withAnimation { editMode = .inactive }
                    }
                    .accessibilityIdentifier("filtervalues.done")
                } else {
                    Button("Edit") {
                        withAnimation { editMode = .active }
                    }
                    .accessibilityIdentifier("filtervalues.edit")
                }
            }
        }
        .navigationDestination(isPresented: $showsUnassignedSetting) {
            UnassignedSettingView(section: section, dimension: dimension)
        }
        .sheet(item: $renamed, onDismiss: {
            guard renameFailed else { return }
            renameFailed = false
            errorMessage = Self.saveFailed
        }) { value in
            ValueRenameView(title: "Edit \(dimension.singularTitle)", name: value.display) { name in
                rename(value, to: name)
            }
        }
        .alert(errorMessage ?? "", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
        ) {}
    }

    private func link(to value: FilterValue) -> some View {
        NavigationLink(value: scope(of: value)) {
            row(value)
        }
        .accessibilityLabel(value.display)
        .accessibilityValue("\(value.count)")
    }

    private func row(_ value: FilterValue) -> some View {
        LabeledContent {
            Text(value.count, format: .number)
        } label: {
            if dimension == .field(.platform) && !value.key.isEmpty {
                HStack(spacing: 12) {
                    PlatformIcon(stored: value.display)
                        .foregroundStyle(section.accentColor)
                        .frame(width: 56)
                    Text(value.display)
                }
            } else {
                Text(value.display)
            }
        }
    }

    private var unassignedSettingRow: some View {
        let state = showsUnassigned ? "Show" : "Hide"
        return Button {
            showsUnassignedSetting = true
        } label: {
            LabeledContent {
                Text(state)
            } label: {
                HStack(spacing: 12) {
                    // Looks like the red minus of the rows below, but only marks the row.
                    Image(systemName: "minus.circle.fill")
                        .font(.title2)
                        .foregroundStyle(section.accentColor)
                        .accessibilityHidden(true)
                    Text(CatalogFilter.unassigned)
                }
            }
            .contentShape(Rectangle())
        }
        .foregroundStyle(.primary)
        .accessibilityLabel(CatalogFilter.unassigned)
        .accessibilityValue(state)
        .accessibilityIdentifier("filtervalue.unassigned")
    }

    private static let saveFailed = "Couldn't save changes."

    private func delete(_ values: [FilterValue]) {
        for value in values {
            _ = CatalogValueEditor.remove(key: value.key, dimension: dimension, in: items)
        }
        if !save() { errorMessage = Self.saveFailed }
    }

    /// Runs from the sheet, which closes right after.
    private func rename(_ value: FilterValue, to name: String) {
        _ = CatalogValueEditor.rename(key: value.key, to: name, dimension: dimension, in: items)
        if !save() { renameFailed = true }
    }

    /// False, with the changes undone, if they could not be saved.
    private func save() -> Bool {
        do {
            try context.save()
            return true
        } catch {
            context.rollback()
            return false
        }
    }

    private func scope(of value: FilterValue) -> CatalogScope {
        CatalogScope(sections: section.browseSections, primary: section, title: value.display,
                     presetDimension: dimension,
                     preset: CatalogFilter.Selection(key: value.key, display: value.display))
    }
}

/// Whether the list this comes from shows "Unassigned" out of Edit mode.
private struct UnassignedSettingView: View {
    @AppStorage private var shows: Bool

    init(section: CatalogSection, dimension: FilterDimension) {
        _shows = AppStorage(wrappedValue: false,
                            UnassignedVisibility.key(section: section, dimension: dimension))
    }

    var body: some View {
        Form {
            Toggle("Show", isOn: $shows)
                .accessibilityIdentifier("unassigned.show")
        }
        .navigationTitle(CatalogFilter.unassigned)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The sheet that renames one value.
private struct ValueRenameView: View {
    let title: String
    let save: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String

    init(title: String, name: String, save: @escaping (String) -> Void) {
        self.title = title
        self.save = save
        _name = State(initialValue: name)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("valueeditor.name")
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                        .accessibilityIdentifier("valueeditor.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: "checkmark") {
                        save(name)
                        dismiss()
                    }
                    .disabled(ItemDraft.normalized(name).isEmpty)
                    .accessibilityIdentifier("valueeditor.save")
                }
            }
        }
    }
}
