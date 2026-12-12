import Testing
import Foundation
@testable import ContentManager

@Test func keychainRoundTripAndOverwriteAndDelete() throws {
    let k = KeychainSecretStore(service: "test.\(UUID().uuidString)")
    try k.write("one", account: "a"); try k.write("two", account: "a")
    #expect(try k.read(account: "a") == "two")
    try k.delete(account: "a"); try k.delete(account: "a")   // second delete must not throw
    #expect(try k.read(account: "a") == nil)
}
