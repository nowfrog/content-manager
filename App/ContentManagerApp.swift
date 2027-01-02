import BackgroundTasks
import OSLog
import SwiftUI
import SwiftData

@main
struct ContentManagerApp: App {
    @State private var keys: APIKeyStore
    /// Held by the app itself: a rebuilt root must not lose a running import and allow a second one.
    @State private var importOwner: ImportOwner
    @State private var online: OnlineServices
    private let container: Result<ModelContainer, Error>
    /// Nil when the catalog could not be opened.
    @State private var refresh: RefreshCoordinator?
    /// False in UI tests, which a system permission alert would block.
    private let asksForNotifications: Bool
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let store = KeychainSecretStore()
        var inMemory = false
        var seed = false
        var showcase = false
        var asksForNotifications = true
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-resetKeychainForUITests") {
            for key in APIKey.allCases { try? store.delete(account: key.rawValue) }
        }
        inMemory = args.contains("-uiTestingInMemoryStore")
        asksForNotifications = !inMemory && !args.contains("-resetKeychainForUITests")
        // UI tests start without earlier covers.
        if inMemory {
            // Usually there is nothing to remove.
            try? FileManager.default.removeItem(at: CoverStore.uiTestingDirectory)
            // Every launch is a first one for the release check and the refresh.
            UserDefaults.standard.removeObject(forKey: ReleaseChecker.lastCheckDayKey)
            UserDefaults.standard.removeObject(forKey: RefreshCoordinator.lastNetworkKey)
        }
        // Sample data only ever goes into the in-memory catalog, never into the stored one.
        seed = inMemory && args.contains("-seedSampleCatalog")
        showcase = inMemory && args.contains("-seedShowcase")
        if args.contains("-uiTestingResetStore") { CatalogStore.deletePersistentStore() }
        #endif
        // Comic Vine was removed in 0.2.0: drop its leftover key. Runs on every launch; harmless.
        try? store.delete(account: "comicVineAPIKey")
        let keyStore = APIKeyStore(store: store)
        _keys = State(initialValue: keyStore)
        // `inMemory` is only ever true in DEBUG: UI tests must never go online.
        let http: any HTTPClient = inMemory ? OfflineHTTPClient() : URLSessionHTTPClient()
        let services = OnlineServices(keys: keyStore, http: http)
        _online = State(initialValue: services)
        self.asksForNotifications = asksForNotifications

        let result = Result { try CatalogStore.makeContainer(inMemory: inMemory) }
        if case .success(let c) = result {
            CatalogStore.deleteUnusedCovers(context: c.mainContext, coverStore: .shared)
        }
        #if DEBUG
        if seed, case .success(let c) = result {
            CatalogStore.seedSample(into: c.mainContext)
            do {
                try c.mainContext.save()
            } catch {
                assertionFailure("Could not save the sample catalog: \(error)")
            }
            if ProcessInfo.processInfo.arguments.contains("-uiTestingSeedCovers") {
                Task { @MainActor in
                    do {
                        try await CatalogStore.seedCovers(into: c.mainContext, coverStore: .shared)
                    } catch {
                        assertionFailure("Could not seed the sample covers: \(error)")
                    }
                }
            }
        }
        // The invented showcase catalog, likewise only into the in-memory catalog.
        if showcase, case .success(let c) = result {
            CatalogStore.seedShowcase(into: c.mainContext)
            do {
                try c.mainContext.save()
            } catch {
                assertionFailure("Could not save the showcase catalog: \(error)")
            }
        }
        // Made-up issues for UI tests, likewise only into the in-memory catalog.
        if inMemory, ProcessInfo.processInfo.arguments.contains("-uiTestingSeedIssues"), case .success(let c) = result {
            CatalogStore.seedIssues(into: c.mainContext)
            do {
                try c.mainContext.save()
            } catch {
                assertionFailure("Could not save the sample issues: \(error)")
            }
        }
        #endif
        container = result
        let refresh = (try? result.get()).map { container in
            RefreshCoordinator(container: container, episodes: services.sources.tvmaze,
                               releases: OnlineReleaseInfo(sources: services.sources),
                               notifier: GatedNotifier.system)
        }
        let importOwner = ImportOwner()
        if let refresh {
            // An import rewrites the shows the refresh is downloading, and leaves them without
            // episodes: the refresh stops first, waits while it runs and then starts over.
            refresh.isBlocked = { importOwner.isImporting }
            importOwner.willImport = { await refresh.cancel() }
            importOwner.didImport = { Task { await refresh.run() } }
        }
        _refresh = State(initialValue: refresh)
        _importOwner = State(initialValue: importOwner)
        // Before anything can post one.
        ForegroundNotifications.install()
    }

    var body: some Scene {
        WindowGroup {
            switch container {
            case .success(let c):
                RootTabView()
                    .environment(keys)
                    .environment(importOwner)
                    .environment(online)
                    .modelContainer(c)
                    .task {
                        if asksForNotifications, NotificationPreferences.isEnabled() {
                            // iOS asks the user only while it is not yet decided.
                            await NotificationPreferences.requestAuthorization()
                        }
                        await refresh?.launch()
                    }
            case .failure(let error):
                CatalogErrorView(message: "\(error.localizedDescription)\n\n\(String(describing: error))")
            }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                Self.scheduleRefresh()
            case .active:
                // iOS can keep the app in memory for days: the release day comes while it waits.
                Task { await refresh?.becameActive() }
            default:
                break
            }
        }
        .backgroundTask(.appRefresh(RefreshCoordinator.taskIdentifier)) { [refresh] in
            // The next one, so that they go on while the app is not opened.
            Self.scheduleRefresh()
            // Does nothing while an import is rewriting the catalog.
            await refresh?.run()
        }
    }

    /// Asks iOS to wake the app for a refresh, no sooner than in 12 hours.
    private nonisolated static func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: RefreshCoordinator.taskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 12 * 60 * 60)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
            // The simulator and a device with Background App Refresh off refuse.
            Logger(subsystem: "com.nowfrog.contentmanager", category: "refresh")
                .info("Could not schedule the refresh: \(String(describing: error), privacy: .public)")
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
