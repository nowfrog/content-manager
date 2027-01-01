@testable import ContentManager

/// Keeps every notification instead of showing it.
actor RecordingNotifier: LocalNotifier {
    private(set) var posted: [LocalNotification] = []

    func post(_ n: LocalNotification) async {
        posted.append(n)
    }
}
