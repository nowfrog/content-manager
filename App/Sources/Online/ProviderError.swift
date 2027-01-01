import Foundation

/// Why an online request gave no result.
enum ProviderError: Error, Equatable {
    case missingKey, offline, unauthorized, rateLimited
    /// The HTTP status, or 0 when the request failed without one.
    case server(Int)
    case badData

    var message: String {
        switch self {
        case .missingKey: "Add your API key in Settings"
        case .offline: "You're offline"
        case .unauthorized: "Your API key was refused. Check it in Settings."
        case .rateLimited, .server, .badData: "Couldn't search. Try again."
        }
    }

    static func from(_ error: any Error) -> ProviderError {
        if let error = error as? ProviderError { return error }
        switch (error as? URLError)?.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .cannotFindHost:
            return .offline
        default:
            return .server(0)
        }
    }
}
