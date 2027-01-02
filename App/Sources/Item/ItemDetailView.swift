import SwiftData
import SwiftUI

/// One item of the catalog: cover, facts and status, with editing, cover changes and deletion.
struct ItemDetailView: View {
    let item: CatalogItem

    @State private var showsEditor = false
    @State private var showsCoverPicker = false
    @State private var showsCoverViewer = false
    @State private var confirmsDelete = false
    @State private var asksToClearTicks = false
    /// True while a picked image is being read.
    @State private var isLoadingCover = false
    @State private var isSavingCover = false
    @State private var errorMessage: String?
    /// Where the scroll view starts on screen, and how far its content is inset under the bars:
    /// together, where the navigation bar ends. A tap above that is not on the cover.
    @State private var scrollTop: CGFloat = 0
    @State private var barInset: CGFloat = 0

    @Namespace private var coverTransition
    private static let coverTransitionID = "cover"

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
                VStack(spacing: 8) {
                    heading
                    if item.section == .tvShows { TVShowHeader(show: item) }
                }
                statusButtons
                    .clearTicksQuestion(isPresented: $asksToClearTicks, of: item) { reportSaveFailure() }
                if item.section == .tvShows {
                    TVShowSeasons(show: item) { reportSaveFailure() }
                        .disabled(isChangingCover)
                }
                fields
            }
            .padding()
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.frame(in: .global).minY
        } action: { scrollTop = $0 }
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.contentInsets.top
        } action: { _, inset in barInset = inset }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(item.title)
        .navigationBarTitleDisplayMode(.inline)
        // The title is on the screen already, in full.
        .toolbar(removing: .title)
        .toolbar { toolbar }
        .sheet(isPresented: $showsEditor) {
            ItemEditorView(mode: .edit(item))
        }
        .fullScreenCover(isPresented: $showsCoverViewer) {
            if let fileName = item.coverFileName {
                // Zooms out of the cover and back into it, like Photos.
                CoverViewer(fileName: fileName, title: item.title)
                    .navigationTransition(.zoom(sourceID: Self.coverTransitionID, in: coverTransition))
            }
        }
    }

    // MARK: - Cover and heading

    /// Tapping the cover opens it full screen; a placeholder has nothing to open.
    /// Only the image itself takes the tap, and never where it has scrolled under the bar.
    @ViewBuilder
    private var cover: some View {
        if item.coverFileName != nil {
            coverArt
                .matchedTransitionSource(id: Self.coverTransitionID, in: coverTransition) { source in
                    source.clipShape(.rect(cornerRadius: 18))
                }
                .contentShape(.rect(cornerRadius: 18))
                .onTapGesture(coordinateSpace: .global) { location in
                    // Under the glass bar, touches that miss its buttons reach the content.
                    guard location.y > scrollTop + barInset else { return }
                    openCover()
                }
                .disabled(isChangingCover)
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Shows the cover full screen")
                .accessibilityAction { openCover() }
                .accessibilityIdentifier("detail.cover")
        } else {
            coverArt
                .accessibilityIdentifier("detail.cover")
        }
    }

    private func openCover() {
        guard !isChangingCover else { return }
        showsCoverViewer = true
    }

    private var coverArt: some View {
        CoverImage(fileName: item.coverFileName, title: item.title, subtitle: item.coverSubtitle,
                   thumbnail: false, fitting: CGSize(width: 260, height: 390))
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
                Text(verbatim: "(\(item.year.displayText))")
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
            let title = Text(status.title)
                .font(.subheadline.weight(.medium))
            // The prominent button's white text does not read on yellow.
            if item.status == status && status.tone == .yellow {
                title.foregroundStyle(.black).lineLimit(1).fixedSize()
            } else {
                title.lineLimit(1).fixedSize()
            }
        }
        .buttonBorderShape(.capsule)
        .accessibilityIdentifier("detail.status.\(status.rawValue)")

        if item.status == status {
            button.buttonStyle(.glassProminent)
                .tint(status.color)
                .accessibilityAddTraits(.isSelected)
        } else {
            button.buttonStyle(.glass)
        }
    }

    // MARK: - Fields

    private struct FilledField: Identifiable {
        let id: String
        let title: String
        let systemImage: String
        let value: String
        /// The stored platform, whose logo goes before the value.
        var platform: String?
    }

    private var filledFields: [FilledField] {
        var rows = item.section.manualFields.compactMap { field -> FilledField? in
            let value = switch field {
            case .authors: item.authors.joined(separator: ", ")
            case .series: item.series
            case .volume: item.volume
            case .language: item.language
            case .directors: item.directors.joined(separator: ", ")
            case .actors: item.actors.joined(separator: ", ")
            case .platform: GamePlatform.displayName(item.platform)
            case .region: item.region?.title ?? ""
            }
            guard !value.isEmpty else { return nil }
            return FilledField(id: field.rawValue, title: field.title, systemImage: field.systemImage, value: value,
                               platform: field == .platform ? item.platform : nil)
        }
        let release = ReleaseText.text(for: item, today: AppDay.today())
        if !release.isEmpty {
            rows.append(FilledField(id: "releaseDate", title: item.section.browseTitle(for: .year),
                                    systemImage: FilterDimension.year.systemImage, value: release))
        }
        return rows
    }

    @ViewBuilder
    private var fields: some View {
        let rows = filledFields
        if !rows.isEmpty {
            card {
                ForEach(rows) { row in
                    if row.id != rows.first?.id { Divider() }
                    LabeledContent {
                        HStack(spacing: 8) {
                            if let platform = row.platform {
                                PlatformIcon(stored: platform)
                                    .foregroundStyle(item.section.accentColor)
                            }
                            Text(row.value).multilineTextAlignment(.trailing)
                        }
                    } label: {
                        FieldLabel(title: row.title, systemImage: row.systemImage, section: item.section)
                    }
                    .padding(.vertical, 14)
                    .accessibilityIdentifier("detail.field.\(row.id)")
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
                        Task { await changeCover(to: nil) }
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
                await changeCover(to: data)
            }
        }
    }

    // MARK: - Changes

    private func setStatus(_ status: ItemStatus) {
        guard item.status != status, let context = item.modelContext else { return }
        var followUp = StatusFollowUp.none
        if item.section == .tvShows {
            followUp = ShowTicks.setStatus(status, of: item, today: AppDay.today())
        } else {
            item.status = status
        }
        do {
            try context.save()
            asksToClearTicks = followUp == .askToClearTicks
        } catch {
            context.rollback()
            reportSaveFailure()
        }
    }

    private func reportSaveFailure() {
        errorMessage = "Couldn't save changes."
    }

    /// Changes only the cover, or removes it when `data` is nil.
    private func changeCover(to data: Data?) async {
        // It can have been deleted from another tab while the image was loading.
        guard !isGone else { return }
        // Controls stay off meanwhile, so that two changes cannot overlap.
        isSavingCover = true
        defer { isSavingCover = false }
        do {
            try await ItemDraft.changeCover(of: item, to: data, coverStore: .shared)
        } catch {
            errorMessage = if case CoverError.notAnImage = error {
                error.localizedDescription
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
