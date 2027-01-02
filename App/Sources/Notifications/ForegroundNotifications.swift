import UserNotifications

// RED stub: replaced by the real delegate in the next commit.
final class ForegroundNotifications: NSObject, UNUserNotificationCenterDelegate, Sendable {
    static let shared = ForegroundNotifications()
    static let presentation: UNNotificationPresentationOptions = []
}
