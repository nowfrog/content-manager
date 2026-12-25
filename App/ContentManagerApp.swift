import SwiftUI
import SwiftData

@main
struct ContentManagerApp: App {
    @State private var keys: APIKeyStore
    private let container: Result<ModelContainer, Error>

    init() {
        let store = KeychainSecretStore()
        var inMemory = false
        var seed = false
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-resetKeychainForUITests") {
            for key in APIKey.allCases { try? store.delete(account: key.rawValue) }
        }
        inMemory = args.contains("-uiTestingInMemoryStore")
        // UI tests start from the default sort order.
        if inMemory {
            for section in CatalogSection.allCases {
                UserDefaults.standard.removeObject(forKey: "sort.\(section.rawValue)")
                UserDefaults.standard.removeObject(forKey: "sort.\(section.rawValue).ascending")
            }
        }
        seed = args.contains("-seedSampleCatalog")
        if args.contains("-uiTestingResetStore") { CatalogStore.deletePersistentStore() }
        #endif
        // Comic Vine was removed in 0.2.0: drop its leftover key. Runs on every launch; harmless.
        try? store.delete(account: "comicVineAPIKey")
        _keys = State(initialValue: APIKeyStore(store: store))

        let result = Result { try CatalogStore.makeContainer(inMemory: inMemory) }
        #if DEBUG
        if seed, case .success(let c) = result {
            CatalogStore.seedSample(into: c.mainContext)
            try? c.mainContext.save()
            if ProcessInfo.processInfo.arguments.contains("-uiTestingSeedCovers") {
                Task { @MainActor in
                    try? await CatalogStore.seedCovers(into: c.mainContext, coverStore: .shared)
                }
            }
        }
        #endif
        container = result
    }

    var body: some Scene {
        WindowGroup {
            switch container {
            case .success(let c):
                RootTabView()
                    .environment(keys)
                    .modelContainer(c)
            case .failure(let error):
                CatalogErrorView(message: "\(error.localizedDescription)\n\n\(String(describing: error))")
            }
        }
    }
}

struct CatalogErrorView: View {
    let message: String

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 48))
                .foregroundStyle(.yellow)
            Text("Could not open the catalog")
                .font(.title2.bold())
            Text(message)
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Text("Do not delete the app: deleting it erases the catalog stored on this device. Restart it, and if the problem persists, send a screenshot of this screen to the developer.")
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("catalogErrorView")
    }
}
