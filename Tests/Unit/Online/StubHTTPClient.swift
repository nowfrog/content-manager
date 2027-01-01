import Foundation
import Testing
@testable import ContentManager

/// Answers from fixtures instead of the network. A URL nobody mapped fails the test.
actor StubHTTPClient: HTTPClient {
    struct Response {
        var status = 200
        var fixture: String?
        var headers: [String: String] = [:]
    }

    private(set) var requests: [URLRequest] = []
    /// Answers for each URL, used in order; the last one repeats.
    private var responses: [String: [Response]]
    private let failure: URLError?

    init(_ responses: [String: [Response]] = [:], failure: URLError? = nil) {
        self.responses = responses
        self.failure = failure
    }

    var urls: [String] { requests.compactMap { $0.url?.absoluteString } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        if let failure { throw failure }
        guard let url = request.url, var queue = responses[url.absoluteString], let next = queue.first else {
            Issue.record("Unmapped URL: \(request.url?.absoluteString ?? "nil")")
            throw URLError(.unsupportedURL)
        }
        if queue.count > 1 {
            queue.removeFirst()
            responses[url.absoluteString] = queue
        }
        let data = try next.fixture.map(Fixtures.data) ?? Data()
        let response = try #require(HTTPURLResponse(
            url: url, statusCode: next.status, httpVersion: nil, headerFields: next.headers))
        return (data, response)
    }
}
