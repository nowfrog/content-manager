import Testing
import Foundation
@testable import ContentManager

@MainActor @Test func savesAndLoadsAKey() throws {
    let s = APIKeyStore(store: InMemorySecretStore())
    try s.set("abc123", for: .tmdbReadAccessToken)
    #expect(s.value(for: .tmdbReadAccessToken) == "abc123")
    #expect(s.hasValue(for: .tmdbReadAccessToken))
}
@MainActor @Test func trimsWhitespaceAndNewlines() throws {
    let s = APIKeyStore(store: InMemorySecretStore())
    try s.set("  abc123\n", for: .tmdbReadAccessToken)
    #expect(s.value(for: .tmdbReadAccessToken) == "abc123")
}
@MainActor @Test func emptyValueDeletesKey() throws {
    let mem = InMemorySecretStore(); let s = APIKeyStore(store: mem)
    try s.set("abc", for: .igdbClientID)
    try s.set("   ", for: .igdbClientID)
    #expect(s.value(for: .igdbClientID) == nil)
    #expect(!s.hasValue(for: .igdbClientID))
    #expect(try mem.read(account: APIKey.igdbClientID.rawValue) == nil)
}
@MainActor @Test func keysAreIndependent() throws {
    let s = APIKeyStore(store: InMemorySecretStore())
    try s.set("id", for: .igdbClientID)
    #expect(s.value(for: .igdbClientSecret) == nil)
}

private struct FailingSecretStore: SecretStore {
    struct Failure: Error {}
    func read(account: String) throws -> String? { throw Failure() }
    func write(_ value: String, account: String) throws { throw Failure() }
    func delete(account: String) throws { throw Failure() }
}

@MainActor @Test func readFailureIsReportedAsUnreadable() {
    let s = APIKeyStore(store: FailingSecretStore())
    #expect(s.status(for: .tmdbReadAccessToken) == .unreadable)
    #expect(s.value(for: .tmdbReadAccessToken) == nil)
}
@MainActor @Test func freshStoreReportsAllKeysNotSet() {
    let s = APIKeyStore(store: InMemorySecretStore())
    #expect(APIKey.allCases == [.tmdbReadAccessToken, .igdbClientID, .igdbClientSecret])
    for key in APIKey.allCases {
        #expect(s.status(for: key) == .notSet)
        #expect(!s.hasValue(for: key))
    }
}
@MainActor @Test func setAndClearThrowWhenStoreFails() {
    let s = APIKeyStore(store: FailingSecretStore())
    #expect(throws: Error.self) { try s.set("abc", for: .igdbClientID) }
    #expect(throws: Error.self) { try s.set("  ", for: .igdbClientID) }
}
