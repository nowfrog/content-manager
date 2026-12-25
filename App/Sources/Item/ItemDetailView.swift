import SwiftData
import SwiftUI

/// One item of the catalog: cover, facts and status, with editing, cover changes and deletion.
struct ItemDetailView: View {
    let item: CatalogItem

    @State private var showsEditor = false
    @State private var showsCoverPicker = false
    @State private var confirmsDelete = false
    /// True while a picked image is being read.
    @State private var isLoadingCover = false
    @State private var isSavingCover = false
    @State private var errorMessage: String?

    @Environment(\.dismiss) private var dismiss

    /// The item can be deleted from another tab while this screen is still on a stack,
    /// and reading a deleted model's values is not safe.
    private var isGone: Bool { item.modelContext == nil || item.isDeleted }

    /// Editing and deleting wait while the cover is changing.
    private var isChangingCover: Bool { isLoadingCover || isSavingCover }

    var body: some View {
        ZStack {
            if !isGone { content }
        }
        .onAppear { if isGone { dismiss() } }
        .alert(errorMessage ?? "", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
        ) {}
    }

    private var content: some View {
        ScrollView {
            VStack(spacing: 24) {
                cover
                heading
                statusButtons
                fields
                notes
                Text(verbatim: "Added \(Calendar(identifier: .gregorian).component(.year, from: item.dateAdded))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("detail.added")
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(item.title)
        .navigationBarTitleDisplayMode(.inline)
        // The title is on the screen already, in full.
        .toolbar(removing: .title)
        .toolbar { toolbar }
        .sheet(isPresented: $showsEditor) {
            ItemEditorView(mode: .edit(item))
        }
    }

    // MARK: - Cover and heading

    private var cover: some View {
        CoverImage(fileName: item.coverFileName, title: item.title, subtitle: item.coverSubtitle,
                   thumbnail: false, fitting: CGSize(width: 260, height: 390))
            .accessibilityIdentifier("detail.cover")
            .overlay {
                if isChangingCover {
                    ZStack {
                        Color.black.opacity(0.4)
                        ProgressView()
                    }
                }
            }
            .clipShape(.rect(cornerRadius: 18))
            // A shadow alone does not show on the dark background.
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.12)) }
            .shadow(color: .black.opacity(0.4), radius: 18, y: 10)
    }

    private var heading: some View {
        VStack(spacing: 4) {
            Text(item.title)
                .font(.title2.bold())
                .accessibilityIdentifier("detail.title")
            if !item.year.displayText.isEmpty {
                Text(item.year.displayText)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("detail.year")
            }
        }
        .multilineTextAlignment(.center)
    }

    // MARK: - Status

    private var statusButtons: some View {
        // Scrolls only where the row does not fit, as with large text sizes.
        ViewThatFits(in: .horizontal) {
            statusRow
            ScrollView(.horizontal) { statusRow }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
        }
        .disabled(isChangingCover)
    }

    private var statusRow: some View {
        GlassEffectContainer {
            HStack(spacing: 8) {
                ForEach(item.section.statuses, id: \.self) { status in
                    statusButton(status)
                }
            }
        }
    }

    @ViewBuilder
    private func statusButton(_ status: ItemStatus) -> some View {
        let button = Button {
            setStatus(status)
        } label: {
            Text(status.title)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .fixedSize()
        }
        .buttonBorderShape(.capsule)
        .accessibilityIdentifier("detail.status.\(status.rawValue)")

        if item.status == status {
            button.buttonStyle(.glassProminent)
                .accessibilityAddTraits(.isSelected)
        } else {
            button.buttonStyle(.glass)
        }
    }

    // MARK: - Fields and notes

    private struct FilledField: Identifiable {
        let id: ManualField
        let value: String
    }

    private var filledFields: [FilledField] {
        item.section.manualFields.compactMap { field -> FilledField? in
            let value = switch field {
            case .authors: item.authors.joined(separator: ", ")
            case .series: item.series
            case .volume: item.volume
            case .language: item.language
            case .directors: item.directors.joined(separator: ", ")
            case .actors: item.actors.joined(separator: ", ")
            case .platform: item.platform
            case .region: item.region?.title ?? ""
            }
            return value.isEmpty ? nil : FilledField(id: field, value: value)
        }
    }

    @ViewBuilder
    private var fields: some View {
        let rows = filledFields
        if !rows.isEmpty {
            card {
                ForEach(rows) { row in
                    if row.id != rows.first?.id { Divider() }
                    LabeledContent(row.id.title) {
                        Text(row.value).multilineTextAlignment(.trailing)
                    }
                    .padding(.vertical, 14)
                    .accessibilityIdentifier("detail.field.\(row.id.rawValue)")
                }
            }
        }
    }

    @ViewBuilder
    private var notes: some View {
        if !item.notes.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Notes")
                    .font(.headline)
                    .padding(.horizontal)
                card {
                    Text(item.notes)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 14)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("detail.notes")
                }
            }
        }
    }

    /// The look of an inset grouped list section.
    private func card<Rows: View>(@ViewBuilder _ rows: () -> Rows) -> some View {
        VStack(spacing: 0) { rows() }
            .padding(.horizontal)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 26))
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button("Edit") { showsEditor = true }
                .disabled(isChangingCover)
                .accessibilityIdentifier("detail.edit")
        }
        ToolbarSpacer(.fixed, placement: .topBarTrailing)
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button("Change Cover", systemImage: "photo") { showsCoverPicker = true }
                if item.coverFileName != nil {
                    Button("Remove Cover", systemImage: "minus.circle") {
                        Task { await changeCover { $0.removeCover = true } }
                    }
                }
                Divider()
                Button("Delete", systemImage: "trash", role: .destructive) { confirmsDelete = true }
            } label: {
                Label("More", systemImage: "ellipsis")
            }
            .disabled(isChangingCover)
            .accessibilityIdentifier("detail.more")
            // On the button that asks, so the question opens from it.
            .confirmationDialog(Text(verbatim: "Delete \"\(item.title)\"? This can't be undone."),
                                isPresented: $confirmsDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { delete() }
                Button("Cancel", role: .cancel) {}
            }
            // Likewise for the choice of where a new cover comes from.
            .coverPicker(isPresented: $showsCoverPicker, isLoading: $isLoadingCover) { data in
                await changeCover { $0.pendingCoverData = data }
            }
        }
    }

    // MARK: - Changes

    private func setStatus(_ status: ItemStatus) {
        guard item.status != status, let context = item.modelContext else { return }
        item.status = status
        do {
            try context.save()
        } catch {
            context.rollback()
            errorMessage = "Couldn't save changes."
        }
    }

    /// Changes only the cover, through the draft that owns the lifecycle of cover files.
    private func changeCover(_ change: (inout ItemDraft) -> Void) async {
        // It can have been deleted from another tab while the image was loading.
        guard !isGone else { return }
        var draft = ItemDraft(item: item)
        change(&draft)
        // Controls stay off meanwhile: the draft would write back the values it was made with.
        isSavingCover = true
        defer { isSavingCover = false }
        do {
            try await draft.apply(to: item, coverStore: .shared)
        } catch {
            errorMessage = if case CoverError.notAnImage = error {
                "Couldn't use this image."
            } else {
                "Couldn't save changes."
            }
        }
    }

    private func delete() {
        do {
            try item.removeFromCatalog(coverStore: .shared)
            dismiss()
        } catch {
            errorMessage = "Couldn't delete the item."
        }
    }
}
