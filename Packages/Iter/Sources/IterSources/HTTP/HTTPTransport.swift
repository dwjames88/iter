import Foundation

/// The seam under `SourceHTTP`: one request in, bytes and a response out. Tests use a scripted fake.
public protocol HTTPTransport: Sendable {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

extension SourceError {
    /// A response body past `RequestPolicy.maxBodyBytes`. It is the "response is unusable" case (`.decoding`): it maps to a
    /// `.sourceError` gap, is not offline, and is not retried (`SourceHTTP` retries only 429/502/503/504, timeouts and dropped
    /// connections, and a body that was too large will be again).
    static func bodyOverLimit(_ limit: Int) -> SourceError {
        .decoding("response body is larger than \(limit) bytes")
    }
}

/// `URLSession` with an ephemeral configuration: no cookies, no `URLCache`, no waiting for connectivity (offline fails
/// at once so the UI can say so), no credential storage.
public struct URLSessionTransport: HTTPTransport {
    private let session: URLSession

    public init() {
        self.init(configuration: Self.makeConfiguration())
    }

    /// The same transport over another configuration (tests add a `URLProtocol` stub to the one `makeConfiguration` returns).
    init(configuration: URLSessionConfiguration) {
        session = URLSession(configuration: configuration)
    }

    static func makeConfiguration() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.waitsForConnectivity = false
        return config
    }

    public func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }
}
