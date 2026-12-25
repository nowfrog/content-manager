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

@MainActor
final class LongJob {
    private let host: any LongJobHost

    init(host: any LongJobHost = UIApplication.shared) {
        self.host = host
    }

    func begin(inBackground: Bool = false) {}

    func end() {}
}
