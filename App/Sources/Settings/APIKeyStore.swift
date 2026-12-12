import Foundation
import Observation

@Observable @MainActor
final class APIKeyStore {
    @ObservationIgnored private let store: SecretStore
    private var version = 0   // bumped on writes so views refresh

    init(store: SecretStore) { self.store = store }

    func value(for key: APIKey) -> String? {
        _ = version
        return (try? store.read(account: key.rawValue)) ?? nil
    }

    func hasValue(for key: APIKey) -> Bool { value(for: key) != nil }

    func set(_ raw: String, for key: APIKey) throws {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            try store.delete(account: key.rawValue)
        } else {
            try store.write(trimmed, account: key.rawValue)
        }
        version += 1
    }
}
