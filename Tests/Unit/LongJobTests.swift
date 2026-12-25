import Testing
import UIKit
@testable import ContentManager

@MainActor private final class FakeHost: LongJobHost {
    var isIdleTimerDisabled = false
    var begun = 0
    var ended: [UIBackgroundTaskIdentifier] = []
    var expire: (@MainActor @Sendable () -> Void)?

    func beginBackgroundTime(onExpiry: @escaping @MainActor @Sendable () -> Void) -> UIBackgroundTaskIdentifier {
        begun += 1
        expire = onExpiry
        return UIBackgroundTaskIdentifier(rawValue: begun)
    }

    func endBackgroundTime(_ identifier: UIBackgroundTaskIdentifier) {
        ended.append(identifier)
    }
}

@MainActor @Test func keepsTheScreenAwakeWhileTheJobRuns() {
    let host = FakeHost()
    let job = LongJob(host: host)

    job.begin()
    #expect(host.isIdleTimerDisabled)
    job.end()

    #expect(!host.isIdleTimerDisabled)
    #expect(host.begun == 0)
}

@MainActor @Test func asksForBackgroundTimeAndGivesItBackOnce() {
    let host = FakeHost()
    let job = LongJob(host: host)

    job.begin(inBackground: true)
    job.begin(inBackground: true)
    #expect(host.begun == 1)
    #expect(host.ended.isEmpty)
    job.end()
    job.end()

    #expect(host.ended == [UIBackgroundTaskIdentifier(rawValue: 1)])
    #expect(!host.isIdleTimerDisabled)
}

@MainActor @Test func endsTheBackgroundTaskWhenItsTimeRunsOut() throws {
    let host = FakeHost()
    let job = LongJob(host: host)
    job.begin(inBackground: true)

    try #require(host.expire)()

    #expect(host.ended == [UIBackgroundTaskIdentifier(rawValue: 1)])
    // The job itself is not over.
    #expect(host.isIdleTimerDisabled)
    job.end()
    #expect(host.ended.count == 1)
}

@MainActor @Test func endingAJobThatNeverBeganChangesNothing() {
    let host = FakeHost()
    host.isIdleTimerDisabled = true

    LongJob(host: host).end()

    #expect(host.isIdleTimerDisabled)
}
