import Foundation
import Observation
import os

enum APIKeyStatus: Equatable { case set, notSet, unreadable }

@Observable @MainActor
final class APIKeyStore {
    @ObservationIgnored private let store: SecretStore
    @ObservationIgnored private let log = Logger(subsystem: "com.nowfrog.contentmanager", category: "keychain")
    private var version = 0   // bumped on writes so views refresh

    init(store: SecretStore) { self.store = store }

    func status(for key: APIKey) -> APIKeyStatus {
        _ = version
        do {
            return try store.read(account: key.rawValue) == nil ? .notSet : .set
        } catch {
            log.error("Reading \(key.rawValue, privacy: .public) failed: \(String(describing: error), privacy: .public)")
            return .unreadable
        }
    }

    func value(for key: APIKey) -> String? {
        _ = version
        do {
            return try store.read(account: key.rawValue)
        } catch {
            log.error("Reading \(key.rawValue, privacy: .public) failed: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    func hasValue(for key: APIKey) -> Bool { value(for: key) != nil }

    func set(_ raw: String, for key: APIKey) throws {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if trimmed.isEmpty {
                try store.delete(account: key.rawValue)
            } else {
                try store.write(trimmed, account: key.rawValue)
            }
        } catch {
            log.error("Saving \(key.rawValue, privacy: .public) failed: \(String(describing: error), privacy: .public)")
            throw error
        }
        version += 1
    }
}
