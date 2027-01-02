import Testing
import UserNotifications
@testable import ContentManager

/// Without a delegate, iOS drops a notification posted while the app is open.
@MainActor @Test func notificationsShowWhileTheAppIsOpen() {
    #expect(ForegroundNotifications.presentation == [.banner, .list, .sound])
    #expect(UNUserNotificationCenter.current().delegate === ForegroundNotifications.shared)
}
