import Foundation

/// Reads the hand-written JSON in `Tests/Fixtures`, copied into the test bundle as a folder.
enum Fixtures {
    private final class Token {}

    static func data(_ path: String) throws -> Data {
        try Data(contentsOf: Bundle(for: Token.self).bundleURL.appending(path: "Fixtures/\(path)"))
    }
}
