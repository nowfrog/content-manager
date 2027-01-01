import Foundation
import OSLog
import UserNotifications

/// The "Release notifications" setting. Off, nothing is posted, but statuses still move.
enum NotificationPreferences {
    static let key = "settings.releaseNotifications"

    /// On unless the user turned it off.
    static func isEnabled(_ d: UserDefaults = .standard) -> Bool {
        d.object(forKey: key) as? Bool ?? true
    }

    /// Asks iOS for permission to show notifications; iOS asks the user only the first time.
    static func requestAuthorization() async {
        do {
            _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            Logger(subsystem: "com.nowfrog.contentmanager", category: "notifications")
                .error("Could not request authorization: \(String(describing: error), privacy: .public)")
        }
    }
}
