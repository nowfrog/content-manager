import Foundation
import OSLog
import UserNotifications

/// A notification shown on the device at once. The id says what it is about:
/// `"release.<itemID>"`, `"episode.<itemID>.<code>"` or `"season.<itemID>.<n>"`.
struct LocalNotification: Equatable, Sendable {
    let id: String
    let title: String
    let body: String
}

/// Where logic posts notifications, so that it can be tested without the system.
protocol LocalNotifier: Sendable {
    func post(_ n: LocalNotification) async
}

/// Posts through `UNUserNotificationCenter`, to be delivered now.
struct SystemNotifier: LocalNotifier {
    private static let log = Logger(subsystem: "com.nowfrog.contentmanager", category: "notifications")

    func post(_ n: LocalNotification) async {
        let content = UNMutableNotificationContent()
        content.title = n.title
        content.body = n.body
        content.sound = .default
        let request = UNNotificationRequest(identifier: n.id, content: content, trigger: nil)
        do {
            try await UNUserNotificationCenter.current().add(request)
        } catch {
            Self.log.error("Could not post \(n.id, privacy: .public): \(String(describing: error), privacy: .public)")
        }
    }
}

/// Posts through `base` only while `isEnabled` says so.
struct GatedNotifier: LocalNotifier {
    /// The system, following the "Release notifications" setting.
    static let system = GatedNotifier(base: SystemNotifier(), isEnabled: { NotificationPreferences.isEnabled() })

    private let base: any LocalNotifier
    private let isEnabled: @Sendable () -> Bool

    init(base: any LocalNotifier, isEnabled: @escaping @Sendable () -> Bool) {
        self.base = base
        self.isEnabled = isEnabled
    }

    func post(_ n: LocalNotification) async {
        guard isEnabled() else { return }
        await base.post(n)
    }
}
