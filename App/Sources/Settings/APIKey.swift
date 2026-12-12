import Foundation

enum APIKey: String, CaseIterable, Identifiable, Sendable {
    case tmdbReadAccessToken, igdbClientID, igdbClientSecret, comicVineAPIKey

    var id: String { rawValue }

    var label: String {
        switch self {
        case .tmdbReadAccessToken: "TMDB Read Access Token"
        case .igdbClientID: "IGDB Client ID"
        case .igdbClientSecret: "IGDB Client Secret"
        case .comicVineAPIKey: "Comic Vine API Key"
        }
    }
}
