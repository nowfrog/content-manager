import AVFoundation
import SwiftData
import SwiftUI

extension EnvironmentValues {
    /// Set by the add screen for the form it pushes: closes the whole sheet once the item is saved.
    @Entry var finishAdding: (@MainActor () -> Void)? = nil
}

/// What the add screen pushes: the empty form, or the form started from a result.
private enum AddDestination: Hashable {
    case manual
    case result(SearchResult)
}

/// The sheet of a section's + (§5): an online search first, then the form, filled in from the
/// picked result or empty with "Add manually". `status` is preselected in the form.
struct AddSearchView: View {
    let section: CatalogSection
    let status: ItemStatus?

    @Query private var items: [CatalogItem]
    @State private var model: AddSearchModel?
    @Environment(OnlineServices.self) private var online
    @Environment(\.dismiss) private var dismiss

    init(section: CatalogSection, status: ItemStatus?) {
        self.section = section
        self.status = status
        let raw = section.rawValue
        _items = Query(filter: #Predicate<CatalogItem> { $0.sectionRaw == raw })
    }

    var body: some View {
        NavigationStack {
            Group {
                if let model {
                    AddSearchList(model: model, status: status)
                } else {
                    Color.clear
                }
            }
            .navigationTitle("Add \(section.singularTitle)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("add.cancel")
                }
            }
            .navigationDestination(for: AddDestination.self) { destination in
                switch destination {
                case .manual:
                    ItemEditorView(mode: .add(section, status: status))
                case .result(let result):
                    ItemEditorView(mode: .add(section, status: status, prefill: result))
                }
            }
        }
        .environment(\.finishAdding, closeSheet)
        .onAppear {
            if model == nil { model = makeModel() }
        }
    }

    private var closeSheet: @MainActor () -> Void {
        { dismiss() }
    }

    private func makeModel() -> AddSearchModel {
        let provider: Result<any MetadataProvider, ProviderError>
        do throws(ProviderError) {
            provider = .success(try online.sources.searchProvider(for: section))
        } catch {
            provider = .failure(error)
        }
        return AddSearchModel(
            section: section, provider: provider,
            isbn: section.searchesByISBN ? online.sources.isbnLookup() : nil,
            catalogKeys: AddSearchModel.catalogKeys(of: items))
    }
}

extension CatalogSection {
    /// Books can be found by the ISBN on their barcode.
    var searchesByISBN: Bool {
        switch self {
        case .books, .comics, .mangas: true
        case .movies, .tvShows, .videogames: false
        }
    }
}

/// The search field, with the results under it and "Add manually" always last.
private struct AddSearchList: View {
    @Bindable var model: AddSearchModel
    let status: ItemStatus?

    @FocusState private var queryFocused: Bool
    @State private var focusedOnce = false
    @State private var showsScanner = false
    /// Why scanning cannot be done, shown in an alert.
    @State private var scanProblem: String?
    /// The scanner closed because the camera failed; told once the sheet is gone, as an alert
    /// asked for while it closes is lost.
    @State private var scannerFailed = false

    var body: some View {
        List {
            content
            Section {
                NavigationLink(value: AddDestination.manual) {
                    Label("Add manually", systemImage: "square.and.pencil")
                }
                .accessibilityIdentifier("add.manual")
            }
        }
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.immediately)
        .safeAreaInset(edge: .top, spacing: 0) { searchBar }
        // Once only: coming back from the form must not open the keyboard again.
        .task {
            guard !focusedOnce else { return }
            focusedOnce = true
            queryFocused = true
            // Asked while the sheet is still coming up, the focus can be lost.
            try? await Task.sleep(for: .milliseconds(500))
            if !queryFocused, model.query.isEmpty { queryFocused = true }
        }
        .sheet(isPresented: $showsScanner, onDismiss: {
            if scannerFailed {
                scannerFailed = false
                scanProblem = ISBNScannerView.cameraUnavailableMessage
            }
        }) {
            NavigationStack {
                ISBNScannerView { isbn in
                    showsScanner = false
                    model.scanned(isbn: isbn)
                } onFailure: {
                    scannerFailed = true
                    showsScanner = false
                }
                .ignoresSafeArea()
                .navigationTitle("Scan ISBN")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showsScanner = false }
                    }
                }
            }
        }
        .alert(scanProblem ?? "", isPresented: Binding(
            get: { scanProblem != nil }, set: { if !$0 { scanProblem = nil } })
        ) {}
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Search \(model.section.title)", text: $model.query)
                .focused($queryFocused)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .accessibilityIdentifier("add.query")
            if !model.query.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") { model.query = "" }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.secondary)
            }
            if model.section.searchesByISBN {
                Button("Scan ISBN", systemImage: "barcode.viewfinder") { scan() }
                    .labelStyle(.iconOnly)
                    .accessibilityIdentifier("add.scan")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.quaternary, in: .capsule)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle:
            EmptyView()
        case .searching:
            Section {
                ProgressView()
                    .frame(maxWidth: .infinity)
            }
        case .noResults:
            Section {
                ContentUnavailableView.search(text: model.query)
            }
        case .message(let message):
            Section {
                ContentUnavailableView(message, systemImage: "exclamationmark.triangle")
            }
        case .results(let results):
            Section {
                ForEach(Array(results.enumerated()), id: \.offset) { index, result in
                    NavigationLink(value: AddDestination.result(result)) {
                        row(result, index: index)
                    }
                    .accessibilityIdentifier("add.result.\(index)")
                }
            }
        }
    }

    private func row(_ result: SearchResult, index: Int) -> some View {
        HStack(spacing: 12) {
            AsyncImage(url: result.coverURL) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    Rectangle().fill(.quaternary)
                }
            }
            .frame(width: 40, height: 60)
            .clipShape(.rect(cornerRadius: 4))
            VStack(alignment: .leading, spacing: 2) {
                Text(result.title)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                if !result.year.displayText.isEmpty {
                    Text(result.year.displayText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if model.section == .videogames, !result.platforms.isEmpty {
                    Text(result.platforms.map(GamePlatform.displayName).joined(separator: ", "))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            if model.isInCatalog(result) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .accessibilityLabel("In your catalog")
                    .accessibilityIdentifier("add.result.\(index).inCatalog")
            }
        }
    }

    private func scan() {
        switch ISBNScannerView.gateHere {
        case .open:
            openScanner()
        case .refused(let problem):
            scanProblem = problem
        case .askForAccess:
            Task {
                _ = await AVCaptureDevice.requestAccess(for: .video)
                switch ISBNScannerView.gateHere {
                case .open: openScanner()
                case .refused(let problem): scanProblem = problem
                // Still unanswered: it cannot be asked again from here.
                case .askForAccess: scanProblem = ISBNScannerView.cameraUnavailableMessage
                }
            }
        }
    }

    private func openScanner() {
        queryFocused = false
        showsScanner = true
    }
}
