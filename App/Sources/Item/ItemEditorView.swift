import OSLog
import SwiftData
import SwiftUI

/// The sheet that edits an item, or the form that adds one, pushed by the add screen.
struct ItemEditorView: View {
    enum Mode {
        /// With a `status`, the form starts with it instead of the section's default;
        /// with a `prefill`, it starts from that search result.
        case add(CatalogSection, status: ItemStatus? = nil, prefill: SearchResult? = nil)
        case edit(CatalogItem)
    }

    private let mode: Mode
    private let section: CatalogSection
    private let original: ItemDraft

    @State private var draft: ItemDraft
    /// The picked image, decoded for the preview.
    @State private var pickedImage: UIImage?
    @State private var showsCoverPicker = false
    /// The picked photo is being read.
    @State private var isLoadingCover = false
    /// The search result's cover is being fetched. Kept apart from the picker's flag, so that the
    /// end of one does not hide that the other is still going.
    @State private var isDownloadingCover = false
    @State private var isSaving = false
    @State private var errorTitle = ""
    @State private var errorMessage: String?
    /// Asked once the show is saved; the editor closes with the answer.
    @State private var asksToClearTicks = false
    /// The search result's cover is fetched once, when the form opens.
    @State private var coverDownloadStarted = false
    @State private var coverDownloadFailed = false
    /// The title last set from the search result: a region change replaces it only while the
    /// user has not edited it.
    @State private var appliedTitle: String
    @State private var titleWarning: String?
    @FocusState private var titleFocused: Bool
    /// The title of the item already in the catalog, while Save asks whether to add another.
    @State private var duplicateTitle: String?

    @Environment(\.modelContext) private var context
    @Environment(OnlineServices.self) private var online
    @Environment(\.dismiss) private var dismiss
    /// Set when the add screen pushed this form: it closes that whole sheet after a save.
    @Environment(\.finishAdding) private var finishAdding

    init(mode: Mode) {
        self.mode = mode
        switch mode {
        case .add(let section, let status, let prefill):
            self.section = section
            original = ItemDraft(section: section, status: status, prefill: prefill)
        case .edit(let item):
            section = item.section
            original = ItemDraft(item: item)
        }
        _draft = State(initialValue: original)
        _appliedTitle = State(initialValue: original.title)
    }

    /// The search result the form was started from.
    private var prefill: SearchResult? {
        if case .add(_, _, let prefill) = mode { prefill } else { nil }
    }

    var body: some View {
        Group {
            if finishAdding != nil {
                // On the add screen's stack, where Cancel goes back to the search. Without a
                // back button, a swipe cannot throw away what was typed either.
                form.navigationBarBackButtonHidden(true)
            } else {
                NavigationStack { form }
            }
        }
        // Answered or dismissed, the question ends the editing; a failure stays on screen.
        .onChange(of: asksToClearTicks) { wasAsking, isAsking in
            if wasAsking, !isAsking, errorMessage == nil { dismiss() }
        }
        // A swipe must not throw away what was typed.
        .interactiveDismissDisabled(draft != original || isSaving)
    }

    private var form: some View {
        Form {
            coverSection
            titleSection
            yearSection
            statusSection
            if draft.status == .upcoming { releaseDateSection }
            ForEach(section.manualFields, id: \.self) { field in
                fieldSection(field)
            }
        }
        .navigationTitle(navigationTitle)
        .navigationBarTitleDisplayMode(.inline)
        .task { await downloadCover() }
        .onChange(of: draft.region) { applyRegionalTitle() }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
                    .disabled(isSaving)
                    .accessibilityIdentifier("editor.cancel")
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }
                    .disabled(draft.validationMessage != nil || isBusyWithCover || isSaving)
                    .accessibilityIdentifier("editor.save")
                    .clearTicksQuestion(isPresented: $asksToClearTicks, of: editedItem) {
                        errorTitle = "Couldn't Save"
                        errorMessage = "The episodes couldn't be unmarked. Please try again."
                    }
            }
        }
        .alert(errorTitle, isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
        ) {} message: {
            Text(errorMessage ?? "")
        }
        .alert("Already in Your Catalog", isPresented: Binding(
            get: { duplicateTitle != nil }, set: { if !$0 { duplicateTitle = nil } })
        ) {
            Button("Add Anyway") { save(checkingDuplicates: false) }
                .accessibilityIdentifier("editor.duplicate.add")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("'\(duplicateTitle ?? "")' is already in \(section.title). Add it anyway?")
        }
    }

    private var navigationTitle: String {
        switch mode {
        case .add: "Add \(section.singularTitle)"
        case .edit: "Edit"
        }
    }

    private var editedItem: CatalogItem? {
        if case .edit(let item) = mode { item } else { nil }
    }

    // MARK: - Cover

    private var existingCover: String? {
        guard case .edit(let item) = mode, !draft.removeCover else { return nil }
        return item.coverFileName
    }

    private var hasCover: Bool { draft.pendingCoverData != nil || existingCover != nil }

    private var isBusyWithCover: Bool { isLoadingCover || isDownloadingCover }

    private var coverSection: some View {
        Section {
            Button {
                showsCoverPicker = true
            } label: {
                coverPreview
                    .frame(width: 140)
                    .overlay {
                        if isBusyWithCover { loadingIndicator }
                    }
                    .clipShape(.rect(cornerRadius: 10))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(hasCover ? "Change Cover" : "Add Cover")
            .accessibilityIdentifier("editor.cover")
            .coverPicker(isPresented: $showsCoverPicker, isLoading: $isLoadingCover) { data in
                await pick(data)
            }
            .listRowBackground(Color.clear)

            if hasCover {
                Button("Remove Cover", role: .destructive) {
                    draft.pendingCoverData = nil
                    draft.removeCover = true
                    pickedImage = nil
                }
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("editor.removeCover")
            }
        } footer: {
            if coverDownloadFailed, !hasCover {
                Text("Couldn't download the cover.")
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("editor.coverDownloadFailed")
            }
        }
    }

    /// Dimmed so the spinner stays visible on any cover.
    private var loadingIndicator: some View {
        ZStack {
            Color.black.opacity(0.4)
            ProgressView()
        }
    }

    @ViewBuilder
    private var coverPreview: some View {
        if let pickedImage {
            Color.clear
                .aspectRatio(2.0 / 3.0, contentMode: .fit)
                .overlay { Image(uiImage: pickedImage).resizable().scaledToFill() }
        } else if let existingCover {
            CoverImage(fileName: existingCover, title: draft.title, subtitle: "", thumbnail: true)
        } else {
            Color(.secondarySystemGroupedBackground)
                .aspectRatio(2.0 / 3.0, contentMode: .fit)
                .overlay {
                    if !isBusyWithCover {
                        Label("Add Cover", systemImage: "photo.badge.plus")
                            .labelStyle(.iconOnly)
                            .font(.largeTitle)
                            .foregroundStyle(.tint)
                    }
                }
        }
    }

    private func pick(_ data: Data) async {
        let image = await Task.detached(priority: .userInitiated) {
            CoverLoader.preview(data, maxPixelSize: CoverStore.thumbnailPixelSize)
        }.value
        guard let image else {
            errorTitle = "Couldn't Load Image"
            errorMessage = CoverError.notAnImage.localizedDescription
            return
        }
        pickedImage = image
        draft.pendingCoverData = data
        draft.removeCover = false
        coverDownloadFailed = false
    }

    /// Fetches the search result's cover, with the spinner on the preview. A failure leaves no
    /// cover, and the footer and, once saved, an issue say so.
    private func downloadCover() async {
        guard !coverDownloadStarted, let url = prefill?.coverURL else { return }
        coverDownloadStarted = true
        isDownloadingCover = true
        defer { isDownloadingCover = false }
        let image: UIImage?
        let data: Data
        do throws(ProviderError) {
            data = try await CoverDownload.data(from: url, http: online.http)
            image = await Task.detached(priority: .userInitiated) {
                CoverLoader.preview(data, maxPixelSize: CoverStore.thumbnailPixelSize)
            }.value
        } catch {
            // Leaving the form cancels the download; it is not a failure to report.
            if Task.isCancelled { coverDownloadStarted = false } else { coverDownloadFailed = true }
            return
        }
        // A cover picked by hand meanwhile stays.
        guard draft.pendingCoverData == nil else { return }
        guard let image else {
            coverDownloadFailed = true
            return
        }
        pickedImage = image
        draft.pendingCoverData = data
    }

    // MARK: - Title, year and status

    private var titleSection: some View {
        Section {
            TextField("Title", text: $draft.title)
                .focused($titleFocused)
                .accessibilityIdentifier("editor.title")
        } header: {
            Text("Title")
        } footer: {
            if let message = draft.titleMessage {
                validationFooter(message)
            } else if let titleWarning, draft.title == appliedTitle {
                Button(titleWarning) { titleFocused = true }
                    .font(.footnote)
                    .multilineTextAlignment(.leading)
                    .accessibilityIdentifier("editor.titleWarning")
            }
        }
    }

    /// A game from search takes the official title of the region picked, unless the user has
    /// edited the title.
    private func applyRegionalTitle() {
        guard section == .videogames, let prefill, draft.title == appliedTitle else { return }
        let regional = RegionalTitle.title(for: draft.region, result: prefill)
        draft.title = ItemDraft.normalized(regional.title)
        appliedTitle = draft.title
        titleWarning = regional.warning
    }

    private var yearSection: some View {
        Section {
            TextField("Year or TBA", text: $draft.yearText)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .accessibilityIdentifier("editor.year")
        } header: {
            Text("Year")
        } footer: {
            validationFooter(draft.yearMessage)
        }
    }

    @ViewBuilder
    private func validationFooter(_ message: String?) -> some View {
        if let message {
            Text(message).foregroundStyle(.red)
        }
    }

    /// Rows rather than a picker: a segmented or menu picker cannot show each status's color.
    private var statusSection: some View {
        Section("Status") {
            ForEach(section.statuses, id: \.self) { status in
                statusRow(status)
            }
        }
    }

    private func statusRow(_ status: ItemStatus) -> some View {
        let isSelected = draft.status == status
        return Button {
            // Tapping the shown default must not count as picking it: it still follows the year.
            if !isSelected { draft.status = status }
        } label: {
            HStack {
                Label {
                    Text(status.title)
                } icon: {
                    StatusDot(status: status)
                }
                .foregroundStyle(Color.primary)
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark").fontWeight(.semibold)
                }
            }
        }
        .accessibilityLabel(status.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("editor.status.\(status.rawValue)")
    }

    // MARK: - Release date

    private var releaseDateSection: some View {
        Section("Release Date") {
            if let day = draft.releaseDay {
                DatePicker("Date", selection: releaseDate(day), displayedComponents: .date)
                    // A release day is Gregorian, whatever the user's calendar.
                    .environment(\.calendar, Self.gregorian)
                    .accessibilityIdentifier("editor.releaseDate")
                Button("Remove Release Date", role: .destructive) { draft.releaseDay = nil }
                    .accessibilityIdentifier("editor.releaseDate.remove")
            } else {
                Button("Add Release Date", systemImage: "plus") { draft.setReleaseDay(AppDay.today()) }
                    .accessibilityIdentifier("editor.releaseDate.add")
            }
        }
    }

    private static var gregorian: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    /// The picker works on instants: noon of the day, which every time zone change leaves in it.
    private func releaseDate(_ day: ReleaseDay) -> Binding<Date> {
        Binding(
            get: {
                Self.gregorian.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12))
                    ?? .now
            },
            set: { draft.setReleaseDay(ReleaseDay.today(now: $0, calendar: Self.gregorian)) })
    }

    // MARK: - Section fields

    @ViewBuilder
    private func fieldSection(_ field: ManualField) -> some View {
        switch field {
        case .authors: NameListSection(title: field.title, singular: "Author", names: $draft.authors)
        case .directors: NameListSection(title: field.title, singular: "Director", names: $draft.directors)
        case .actors: NameListSection(title: field.title, singular: "Actor", names: $draft.actors)
        case .series: textSection(field.title, text: $draft.series, id: "editor.series")
        case .volume: textSection(field.title, text: $draft.volume, id: "editor.volume")
        case .language: textSection(field.title, text: $draft.language, id: "editor.language")
        case .platform: PlatformSection(platform: $draft.platform, released: prefill?.platforms)
        case .region:
            Section {
                Picker(field.title, selection: $draft.region) {
                    Text("None").tag(GameRegion?.none)
                    ForEach(GameRegion.allCases, id: \.self) { region in
                        Text(region.title).tag(GameRegion?.some(region))
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("editor.region")
            }
        }
    }

    private func textSection(_ title: String, text: Binding<String>, id: String) -> some View {
        Section(title) {
            TextField(title, text: text)
                .accessibilityIdentifier(id)
        }
    }

    // MARK: - Saving

    /// A new item from search first checks that the catalog doesn't have it already.
    private func save(checkingDuplicates: Bool = true) {
        if checkingDuplicates, case .add(let section, _, _) = mode, let match = duplicate(in: section) {
            duplicateTitle = match.title
            return
        }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                switch mode {
                case .add(let section, _, _):
                    let item = try await draft.insert(into: context, section: section, coverStore: .shared,
                                                      coverDownloadFailed: coverDownloadFailed && !hasCover)
                    if section == .tvShows, prefill != nil { linkToTVmaze(item) }
                    if let finishAdding { return finishAdding() }
                case .edit(let item):
                    if try await draft.apply(to: item, coverStore: .shared) == .askToClearTicks {
                        asksToClearTicks = true
                        return
                    }
                }
                dismiss()
            } catch {
                errorTitle = "Couldn't Save"
                // Only the app's own errors are sure to read well; SwiftData's do not.
                errorMessage = error is CoverError || error is ItemGone || error is InvalidDraft
                    ? error.localizedDescription : "The item couldn't be saved. Please try again."
            }
        }
    }

    private func duplicate(in section: CatalogSection) -> CatalogItem? {
        let raw = section.rawValue
        let items: [CatalogItem]
        do {
            items = try context.fetch(FetchDescriptor<CatalogItem>(predicate: #Predicate { $0.sectionRaw == raw }))
        } catch {
            // Saving is still allowed: a duplicate is only a warning.
            Logger(subsystem: "com.nowfrog.contentmanager", category: "catalog")
                .error("Could not look for duplicates: \(String(describing: error), privacy: .public)")
            items = []
        }
        return DuplicateCheck.match(section: section, ids: draft.onlineIDs, platform: draft.platform, in: items)
    }

    /// Brings the episodes of a show added from search. It runs on after the sheet closes; what
    /// goes wrong is recorded as an issue about the show.
    private func linkToTVmaze(_ show: CatalogItem) {
        let ids = draft.onlineIDs
        let tmdb = try? online.sources.tmdb(.tv)
        let tvmaze = online.sources.tvmaze
        let context = context
        Task { @MainActor in
            await TVmazeResolver().link(show, ids: ids, tmdb: tmdb, tvmaze: tvmaze, context: context,
                                        notifier: GatedNotifier.system, today: AppDay.today())
        }
    }
}

/// A list of names, one field per row, with swipe to delete.
private struct NameListSection: View {
    private struct Row: Identifiable {
        let id = UUID()
        var name: String
    }

    let title: String
    let singular: String
    @Binding var names: [String]
    /// Rows keep their identity while names are typed, added and deleted.
    @State private var rows: [Row]

    init(title: String, singular: String, names: Binding<[String]>) {
        self.title = title
        self.singular = singular
        _names = names
        _rows = State(initialValue: names.wrappedValue.map { Row(name: $0) })
    }

    /// Every change to the rows goes straight to the draft.
    private var syncedRows: Binding<[Row]> {
        Binding(get: { rows }, set: {
            rows = $0
            names = $0.map(\.name)
        })
    }

    var body: some View {
        Section(title) {
            ForEach(syncedRows) { $row in
                TextField(singular, text: $row.name)
                    .textInputAutocapitalization(.words)
                    .accessibilityIdentifier(
                        "editor.\(singular.lowercased()).\(rows.firstIndex { $0.id == row.id } ?? 0)")
            }
            .onDelete { syncedRows.wrappedValue.remove(atOffsets: $0) }
            Button("Add \(singular)", systemImage: "plus") {
                syncedRows.wrappedValue.append(Row(name: ""))
            }
            .accessibilityIdentifier("editor.add\(singular)")
        }
    }
}

/// The platform: free text, with a menu of the platforms already in the catalog. A game from
/// search also has a button for each platform it came out on, and "Other…" with every known one.
private struct PlatformSection: View {
    @Binding var platform: String
    /// The search result's platforms, as the source names them; nil for a game not from search.
    let released: [String]?

    @Query(filter: #Predicate<CatalogItem> { $0.sectionRaw == "videogames" }, sort: \CatalogItem.dateAdded)
    private var games: [CatalogItem]

    /// One entry per platform whatever its spelling, alphabetically.
    private var known: [String] {
        CatalogFilter.values(for: .field(.platform), in: games)
            .filter { !$0.key.isEmpty }
            .map(\.display)
    }

    /// One per platform, in its short form.
    private var releasedNames: [String] {
        var seen = Set<String>()
        return (released ?? []).map(GamePlatform.displayName).filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    var body: some View {
        Section("Platform") {
            if released != nil { releasedButtons }
            HStack {
                TextField("Platform", text: $platform)
                    .accessibilityIdentifier("editor.platform")
                let names = known
                if !names.isEmpty {
                    Menu {
                        ForEach(names, id: \.self) { name in
                            Button(name) { platform = name }
                        }
                    } label: {
                        Label("Platforms", systemImage: "chevron.up.chevron.down")
                            .labelStyle(.iconOnly)
                    }
                    .accessibilityIdentifier("editor.platformSuggestions")
                }
            }
        }
    }

    private var releasedButtons: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(Array(releasedNames.enumerated()), id: \.element) { index, name in
                    choice(name, isSelected: DuplicateCheck.samePlatform(platform, name)) { platform = name }
                        .accessibilityIdentifier("editor.platform.released.\(index)")
                }
                Menu {
                    ForEach(GamePlatform.allCases, id: \.self) { known in
                        Button(known.code) { platform = known.code }
                    }
                } label: {
                    Text("Other…")
                }
                .menuStyle(.button)
                .buttonStyle(.bordered)
                .accessibilityIdentifier("editor.platform.other")
            }
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private func choice(_ name: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        if isSelected {
            Button(name, action: action).buttonStyle(.borderedProminent)
                .accessibilityAddTraits(.isSelected)
        } else {
            Button(name, action: action).buttonStyle(.bordered)
        }
    }
}
