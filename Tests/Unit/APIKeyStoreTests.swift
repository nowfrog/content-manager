import Testing
import Foundation
@testable import ContentManager

@MainActor @Test func savesAndReadsAKey() throws {
    let s = APIKeyStore(store: InMemorySecretStore())
    try s.set("abc123", for: .tmdbReadAccessToken)
    #expect(s.value(for: .tmdbReadAccessToken) == "abc123")
    #expect(s.hasValue(for: .tmdbReadAccessToken))
}
@MainActor @Test func trimsWhitespaceAndNewlines() throws {
    let s = APIKeyStore(store: InMemorySecretStore())
    try s.set("  abc123\n", for: .comicVineAPIKey)
    #expect(s.value(for: .comicVineAPIKey) == "abc123")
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
