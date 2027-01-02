import UserNotifications

/// Shows the app's notifications while it is open too. Without a delegate, iOS drops a
/// notification posted in the foreground, such as the launch run's "… is out".
final class ForegroundNotifications: NSObject, UNUserNotificationCenterDelegate, Sendable {
    /// Held here: the notification center keeps only a weak reference to its delegate.
    static let shared = ForegroundNotifications()

    static let presentation: UNNotificationPresentationOptions = [.banner, .list, .sound]

    /// Makes this the notification center's delegate.
    static func install() {
        UNUserNotificationCenter.current().delegate = shared
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        Self.presentation
    }
}
