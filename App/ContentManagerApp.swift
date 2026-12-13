import SwiftUI

@main
struct ContentManagerApp: App {
    @State private var keys: APIKeyStore

    init() {
        let store = KeychainSecretStore()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-resetKeychainForUITests") {
            for key in APIKey.allCases { try? store.delete(account: key.rawValue) }
        }
        #endif
        // Comic Vine was removed in 0.2.0: drop its leftover key once.
        try? store.delete(account: "comicVineAPIKey")
        _keys = State(initialValue: APIKeyStore(store: store))
    }

    var body: some Scene {
        WindowGroup {
            NavigationStack { HomeView() }
                .environment(keys)
        }
    }
}
