import Foundation

/// Keeps the Twitch app token that IGDB asks for, in memory only. It is never logged.
actor TwitchTokenCache {
    static let shared = TwitchTokenCache()

    private struct Entry {
        let clientID: String
        let clientSecret: String
        let token: String
        let expiresAt: Date
    }

    private var entry: Entry?

    /// Nil when there is no token for these credentials or it is about to expire.
    func token(clientID: String, clientSecret: String, now: Date) -> String? {
        guard let entry, entry.clientID == clientID, entry.clientSecret == clientSecret,
              now < entry.expiresAt else { return nil }
        return entry.token
    }

    func store(_ token: String, clientID: String, clientSecret: String, expiresAt: Date) {
        entry = Entry(clientID: clientID, clientSecret: clientSecret, token: token, expiresAt: expiresAt)
    }

    /// Forgets `token`, unless a newer one has already taken its place.
    func discard(_ token: String) {
        if entry?.token == token { entry = nil }
    }
}

/// IGDB (https://api-docs.igdb.com), with the user's own Twitch Client ID and Secret.
struct IGDBProvider: MetadataProvider {
    private static let gamesURL = "https://api.igdb.com/v4/games"
    private static let tokenURL = "https://id.twitch.tv/oauth2/token"

    private let clientID: String
    private let clientSecret: String
    private let http: any HTTPClient
    private let tokens: TwitchTokenCache
    private let now: @Sendable () -> Date

    init(
        clientID: String,
        clientSecret: String,
        http: any HTTPClient,
        tokens: TwitchTokenCache = .shared,
        now: @escaping @Sendable () -> Date = { .now }
    ) {
        self.clientID = clientID
        self.clientSecret = clientSecret
        self.http = http
        self.tokens = tokens
        self.now = now
    }

    func search(_ query: String) async throws(ProviderError) -> [SearchResult] {
        // The backslash goes first, so that the ones added for quotes are not doubled.
        let text = query
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let games: [Game] = try await post(
            "search \"\(text)\"; fields name,first_release_date,cover.image_id,platforms.name,"
                + "game_localizations.name,game_localizations.region.identifier,"
                + "game_localizations.region.name; limit 20;")
        return games.compactMap(\.searchResult)
    }

    func releaseInfo(gameID: Int) async throws(ProviderError) -> ReleaseInfo {
        let games: [Release] = try await post("fields first_release_date; where id = \(gameID);")
        // An empty list means there is no such game.
        guard let game = games.first else { throw .server(404) }
        return ReleaseInfo(day: releaseDay(timestamp: game.first_release_date))
    }

    private func post<Response: Decodable>(_ body: String) async throws(ProviderError) -> Response {
        var token = try await validToken()
        var (data, response) = try await send(body, token: token)
        if response.statusCode == 401 {
            // Twitch can revoke a token before it expires: ask for a new one, once.
            await tokens.discard(token)
            token = try await validToken()
            (data, response) = try await send(body, token: token)
        }
        return try response.decoded(data)
    }

    private func send(_ body: String, token: String) async throws(ProviderError) -> (Data, HTTPURLResponse) {
        var request = try URLRequest.to(Self.gamesURL)
        request.httpMethod = "POST"
        request.setValue(clientID, forHTTPHeaderField: "Client-ID")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = Data(body.utf8)
        return try await http.reply(to: request)
    }

    private func validToken() async throws(ProviderError) -> String {
        if let token = await tokens.token(clientID: clientID, clientSecret: clientSecret, now: now()) {
            return token
        }
        var request = try URLRequest.to(
            "\(Self.tokenURL)?client_id=\(clientID.queryEncoded)"
                + "&client_secret=\(clientSecret.queryEncoded)&grant_type=client_credentials")
        request.httpMethod = "POST"
        let requested = now()
        let (data, response) = try await http.reply(to: request)
        // Twitch answers 400 for a Client ID it does not know and 403 for a wrong Secret.
        if response.statusCode == 400 { throw .unauthorized }
        let reply: Token = try response.decoded(data)
        await tokens.store(
            reply.access_token, clientID: clientID, clientSecret: clientSecret,
            expiresAt: requested.addingTimeInterval(TimeInterval(reply.expires_in - 60)))
        return reply.access_token
    }
}

// MARK: - IGDB JSON

private struct Token: Decodable {
    let access_token: String
    let expires_in: Int
}

private struct Release: Decodable {
    let first_release_date: Int?
}

/// IGDB dates are seconds since 1970, at UTC.
private func releaseDay(timestamp: Int?) -> ReleaseDay? {
    guard let timestamp else { return nil }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return ReleaseDay.today(now: Date(timeIntervalSince1970: TimeInterval(timestamp)), calendar: calendar)
}

private struct Game: Decodable {
    struct Cover: Decodable {
        let image_id: String?
    }

    struct Platform: Decodable {
        let name: String?
    }

    struct Localization: Decodable {
        struct Region: Decodable {
            let identifier: String?
            let name: String?
        }

        let name: String?
        let region: Region?

        /// IGDB's regions are "EU", "ja-JP" and "ko-KR", with no North American one: there the
        /// game's own name applies. The other spellings are accepted in case that changes.
        var gameRegion: GameRegion? {
            let identifier = region?.identifier?.lowercased()
            let name = region?.name?.lowercased()
            if ["eu", "europe"].contains(identifier) || name == "europe" { return .pal }
            if ["ja-jp", "jp", "japan"].contains(identifier) || name == "japan" { return .japan }
            if ["na", "north_america", "us", "en-us"].contains(identifier) || name == "north america" {
                return .ntsc
            }
            return nil
        }
    }

    let id: Int
    let name: String?
    let first_release_date: Int?
    let cover: Cover?
    let platforms: [Platform]?
    let game_localizations: [Localization]?

    /// Nil for a game without a name, which could not be shown.
    var searchResult: SearchResult? {
        guard let name else { return nil }
        let release = ReleaseInfo(day: releaseDay(timestamp: first_release_date))
        var titles: [GameRegion: String] = [:]
        for localization in game_localizations ?? [] {
            if let region = localization.gameRegion, let title = localization.name, titles[region] == nil {
                titles[region] = title
            }
        }
        return SearchResult(
            id: "igdb:\(id)",
            title: name,
            year: release.year,
            releaseDay: release.day,
            coverURL: cover?.image_id.flatMap {
                URL(string: "https://images.igdb.com/igdb/image/upload/t_cover_big/\($0).jpg")
            },
            platforms: (platforms ?? []).compactMap(\.name),
            ids: OnlineIDs(igdb: id),
            regionalTitles: titles
        )
    }
}
