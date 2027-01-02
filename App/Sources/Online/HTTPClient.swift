import Foundation

/// The one door to the network, so that providers can be tested without it.
protocol HTTPClient: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

struct URLSessionHTTPClient: HTTPClient {
    var session: URLSession = .shared

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, response)
    }
}

extension HTTPClient {
    /// `send`, with its failure told as a `ProviderError`. The status is left to the caller.
    func reply(to request: URLRequest) async throws(ProviderError) -> (Data, HTTPURLResponse) {
        do {
            return try await send(request)
        } catch {
            throw ProviderError.from(error)
        }
    }

    /// One request whose reply must be a 2xx with the expected JSON.
    func json<Response: Decodable>(for request: URLRequest) async throws(ProviderError) -> Response {
        let (data, response) = try await reply(to: request)
        return try response.decoded(data)
    }
}

extension HTTPURLResponse {
    /// The reply's JSON, if the status is a 2xx.
    func decoded<Response: Decodable>(_ data: Data) throws(ProviderError) -> Response {
        switch statusCode {
        case 200..<300: break
        case 401, 403: throw .unauthorized
        case 429: throw .rateLimited
        default: throw .server(statusCode)
        }
        do {
            return try JSONDecoder().decode(Response.self, from: data)
        } catch {
            throw .badData
        }
    }
}

extension URLRequest {
    /// A request for a URL built from text.
    static func to(_ text: String) throws(ProviderError) -> URLRequest {
        guard let url = URL(string: text) else { throw .badData }
        return URLRequest(url: url)
    }
}

extension String {
    /// For one value in a URL query. Stricter than `.urlQueryAllowed`, which leaves "&" and "+"
    /// to be read as syntax.
    var queryEncoded: String {
        let allowed = CharacterSet(
            charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }
}
