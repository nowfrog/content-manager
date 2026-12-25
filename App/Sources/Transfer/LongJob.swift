import UIKit

/// What a long job needs of the app.
@MainActor
protocol LongJobHost: AnyObject {
    var isIdleTimerDisabled: Bool { get set }
    func beginBackgroundTime(onExpiry: @escaping @MainActor @Sendable () -> Void) -> UIBackgroundTaskIdentifier
    func endBackgroundTime(_ identifier: UIBackgroundTaskIdentifier)
}

extension UIApplication: LongJobHost {
    func beginBackgroundTime(onExpiry: @escaping @MainActor @Sendable () -> Void) -> UIBackgroundTaskIdentifier {
        beginBackgroundTask(expirationHandler: onExpiry)
    }

    func endBackgroundTime(_ identifier: UIBackgroundTaskIdentifier) {
        endBackgroundTask(identifier)
    }
}

/// Keeps the screen awake while a long job runs, so that the phone does not lock and suspend
/// the app half-way. With `inBackground` the job also gets some time if the app is left.
@MainActor
final class LongJob {
    private let host: any LongJobHost
    /// Nil unless a job is running: what `end` puts back.
    private var wasIdleTimerDisabled: Bool?
    private var backgroundTask = UIBackgroundTaskIdentifier.invalid

    init(host: any LongJobHost = UIApplication.shared) {
        self.host = host
    }

    func begin(inBackground: Bool = false) {
        guard wasIdleTimerDisabled == nil else { return }
        wasIdleTimerDisabled = host.isIdleTimerDisabled
        host.isIdleTimerDisabled = true
        if inBackground {
            // A task not ended when its time runs out gets the app killed.
            backgroundTask = host.beginBackgroundTime { [weak self] in self?.endBackgroundTask() }
        }
    }

    /// Does nothing if no job is running.
    func end() {
        guard let wasIdleTimerDisabled else { return }
        host.isIdleTimerDisabled = wasIdleTimerDisabled
        self.wasIdleTimerDisabled = nil
        endBackgroundTask()
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        host.endBackgroundTime(backgroundTask)
        backgroundTask = .invalid
    }
}
