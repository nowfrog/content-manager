import Foundation
import OSLog
import SwiftData

/// What runs at launch, whenever the app comes back to the foreground, after an import and in the
/// background: the local release check every time, and at most once a day the network update of
/// episodes and release dates (§1.2, §4.1).
///
/// It saves the main context between requests, so it must never run because of something the user
/// is doing, nor while an import rewrites the catalog (`isBlocked`, `cancel`).
@MainActor
final class RefreshCoordinator {
    private static let log = Logger(subsystem: "com.nowfrog.contentmanager", category: "refresh")

    /// When the last network update that worked started.
    static let lastNetworkKey = "refresh.lastNetwork"

    private static let day: TimeInterval = 24 * 60 * 60
    /// Between two shows: TVmaze allows about 20 requests in 10 seconds.
    static let requestSpacing = Duration.milliseconds(500)
    /// Before asking again for a show TVmaze refused as too many requests.
    static let rateLimitPause = Duration.seconds(10)

    /// The background task's identifier. An app re-signed by a sideloading tool gets another
    /// bundle identifier but keeps the built Info.plist, so what that declares wins: iOS accepts
    /// no other.
    nonisolated static var taskIdentifier: String {
        let own = (Bundle.main.bundleIdentifier ?? "") + ".refresh"
        let declared = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String]
        guard let declared, !declared.contains(own) else { return own }
        return declared.first ?? own
    }

    private let container: ModelContainer
    private let episodes: any EpisodeProvider
    private let releases: any ReleaseInfoProvider
    private let notifier: any LocalNotifier
    private let defaults: UserDefaults
    private let now: () -> Date
    private let today: () -> ReleaseDay
    private let pause: @Sendable (Duration) async throws -> Void

    /// True while something else rewrites the catalog: a run then does nothing.
    var isBlocked: @MainActor () -> Bool = { false }

    private var current: Task<Void, Never>?
    private var launched = false

    init(container: ModelContainer,
         episodes: any EpisodeProvider,
         releases: any ReleaseInfoProvider,
         notifier: any LocalNotifier,
         defaults: UserDefaults = .standard,
         now: @escaping () -> Date = { .now },
         today: @escaping () -> ReleaseDay = { AppDay.today() },
         pause: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.container = container
        self.episodes = episodes
        self.releases = releases
        self.notifier = notifier
        self.defaults = defaults
        self.now = now
        self.today = today
        self.pause = pause
    }

    /// `run`, the first time only: a root view that comes back is not another launch.
    func launch() async {
        guard !launched else { return }
        launched = true
        await run()
    }

    /// `run`, once `launch` has: at launch the first run waits for the notification permission.
    func becameActive() async {
        guard launched else { return }
        await run()
    }

    /// Joins the run in progress, if there is one, instead of starting a second.
    func run() async {
        if let current {
            await current.value
            return
        }
        guard !isBlocked() else { return }
        let task = Task { await refresh() }
        current = task
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        if current == task { current = nil }
    }

    /// Stops the run in progress, if there is one, and returns once it has.
    func cancel() async {
        guard let task = current else { return }
        task.cancel()
        await task.value
        if current == task { current = nil }
    }

    // MARK: - The run

    private enum Outcome {
        case complete, incomplete
        /// Offline or cancelled: nothing more to ask.
        case stopped
    }

    private func refresh() async {
        // Before any sync: a sync would otherwise announce the same episode again.
        await checkReleases()

        let started = now()
        let last = defaults.object(forKey: Self.lastNetworkKey) as? Date
        let age = last.map { started.timeIntervalSince($0) }
        // A clock set backwards is no reason to wait.
        if let age, age >= 0, age <= Self.day {
            // A show never downloaded does not wait: until then it looks up to date.
            let new = linkedShows().filter { $0.episodes.isEmpty && $0.tvmazeUpdated == nil }.map(\.id)
            _ = await sync(new)
            return
        }

        let outcome = await updateShows(age: age)
        guard outcome != .stopped, !Task.isCancelled else { return }
        await ReleaseDateRefresher(now: now).run(context: container.mainContext, provider: releases)
        guard !Task.isCancelled else { return }
        await checkReleases()
        if outcome == .complete { defaults.set(started, forKey: Self.lastNetworkKey) }
    }

    private func checkReleases() async {
        let checker = ReleaseChecker(context: container.mainContext, notifier: notifier, defaults: defaults)
        do {
            _ = try await checker.run(today: today())
        } catch {
            Self.log.error("Release check failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Downloads the shows that have no episodes yet, then the ones TVmaze has changed. `age` is
    /// how long ago the last update was; past a week, or with none, every show is fetched.
    private func updateShows(age: TimeInterval?) async -> Outcome {
        let shows = linkedShows()
        // An ended show is not fetched again once downloaded.
        let missing = shows.filter {
            $0.episodes.isEmpty && ($0.tvShowStatus != "Ended" || $0.tvmazeUpdated == nil)
        }.map(\.id)
        let first = await sync(missing)
        if first == .stopped { return .stopped }

        let others = linkedShows().filter { $0.tvShowStatus != "Ended" && !missing.contains($0.id) }
        var changed = others.map(\.id)
        // The network part runs only after a day, so the window is never TVmaze's "day".
        if let age, age < 7 * Self.day, !others.isEmpty {
            do throws(ProviderError) {
                let updates = try await episodes.updatedShows(.week)
                changed = linkedShows().filter { show in
                    guard changed.contains(show.id), let id = show.tvmazeID, let stamp = updates[id] else {
                        return false
                    }
                    return show.tvmazeUpdated.map { $0 < stamp } ?? true
                }.map(\.id)
            } catch {
                if error == .offline || Task.isCancelled { return .stopped }
                if error != .server(0) {
                    Self.log.error("TVmaze updates failed: \(String(describing: error), privacy: .public)")
                }
                return .incomplete
            }
        }
        let second = await sync(changed)
        return second == .complete ? first : second
    }

    /// One show after the other, paced for TVmaze. A show refused as too many requests is asked
    /// for again once, after a longer pause.
    private func sync(_ ids: [UUID]) async -> Outcome {
        let sync = EpisodeSync(provider: episodes, context: container.mainContext, notifier: notifier)
        var outcome = Outcome.complete
        var asked = false
        for id in ids {
            var retried = false
            attempts: while true {
                if Task.isCancelled { return .stopped }
                if asked {
                    do {
                        try await pause(retried ? Self.rateLimitPause : Self.requestSpacing)
                    } catch {
                        // Cancelled.
                        return .stopped
                    }
                }
                // Looked up each time: the user can delete shows while a request is out.
                guard let show = linkedShows().first(where: { $0.id == id }) else { break attempts }
                asked = true
                do throws(ProviderError) {
                    try await sync.sync(show, today: today())
                } catch {
                    switch error {
                    case .rateLimited where !retried:
                        retried = true
                        continue attempts
                    case .offline:
                        return .stopped
                    case .server(404):
                        // TVmaze no longer has it: trying again will not help.
                        Self.log.error("A linked show is gone from TVmaze")
                    case .server(0):
                        // A cancelled request.
                        outcome = .incomplete
                    default:
                        Self.log.error("Episode sync failed: \(String(describing: error), privacy: .public)")
                        outcome = .incomplete
                    }
                }
                break attempts
            }
        }
        return outcome
    }

    private func linkedShows() -> [CatalogItem] {
        let section = CatalogSection.tvShows.rawValue
        do {
            return try container.mainContext.fetch(FetchDescriptor<CatalogItem>(
                predicate: #Predicate { $0.sectionRaw == section },
                sortBy: [SortDescriptor(\.title)])).filter { $0.tvmazeID != nil }
        } catch {
            Self.log.error("Could not read the shows: \(String(describing: error), privacy: .public)")
            return []
        }
    }
}
