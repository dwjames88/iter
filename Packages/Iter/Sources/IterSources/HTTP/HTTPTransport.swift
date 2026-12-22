import Foundation
import Synchronization

/// The seam under `SourceHTTP`: one request in, bytes and a response out. Tests use a scripted fake.
public protocol HTTPTransport: Sendable {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)

    /// `data(for:)` with a ceiling on the body (`RequestPolicy.maxBodyBytes`; `SourceHTTP` calls this only when a cap is set).
    /// A 2xx response whose body is over `maxBodyBytes` bytes throws `SourceError.bodyOverLimit` and returns nothing; exactly
    /// `maxBodyBytes` passes. A transport that can stop a transfer should do so as soon as the cap is passed. The default
    /// below runs `data(for:)` and checks the size afterwards, so a fake that only implements `data(for:)` still obeys it.
    func data(for request: URLRequest, maxBodyBytes: Int) async throws -> (Data, HTTPURLResponse)
}

extension HTTPTransport {
    public func data(for request: URLRequest, maxBodyBytes: Int) async throws -> (Data, HTTPURLResponse) {
        let (data, http) = try await self.data(for: request)
        if (200..<300).contains(http.statusCode), data.count > max(0, maxBodyBytes) {
            throw SourceError.bodyOverLimit(max(0, maxBodyBytes))
        }
        return (data, http)
    }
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

    /// A capped download runs on a session of its own (same configuration) whose delegate sees every chunk, counts it and
    /// cancels the task as soon as the body is over the cap. Only requests with a cap come here: `data(for:)` above, the
    /// one every uncapped request uses, is untouched.
    public func data(for request: URLRequest, maxBodyBytes: Int) async throws -> (Data, HTTPURLResponse) {
        let limit = max(0, maxBodyBytes)
        let download = CappedDownload(limit: limit)
        let capped = URLSession(configuration: session.configuration, delegate: download, delegateQueue: nil)
        defer { capped.invalidateAndCancel() }
        let task = capped.dataTask(with: request)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { download.start(task, continuation: $0) }
        } onCancel: {
            download.cancel()
        }
    }
}

/// One capped transfer. It keeps at most `limit` bytes of body plus the one chunk URLSession is handing over; the chunk that
/// would pass the limit is dropped, not kept, and the task is cancelled.
///
/// A 2xx response over the limit fails with `SourceError.bodyOverLimit`: at once, before reading any body, when its
/// `Content-Length` says so, otherwise at the first chunk that takes the total past the limit. Any other status keeps its
/// meaning: `SourceHTTP` reads such a body only for a short excerpt and decides retries from the status alone, so an error
/// page over the limit is stopped the same way but comes back as the status with the bytes read so far.
private final class CappedDownload: NSObject, URLSessionDataDelegate, Sendable {
    fileprivate typealias Completion = CheckedContinuation<(Data, HTTPURLResponse), any Error>

    private struct State {
        var body = Data()
        var response: HTTPURLResponse?
        /// Set when this class stopped the transfer because a 2xx body was over the limit.
        var failure: (any Error)?
        /// Set when this class stopped the transfer of a non-2xx body that was over the limit.
        var truncated = false
        var continuation: Completion?
        var task: URLSessionDataTask?
        var cancelRequested = false
    }

    private let limit: Int
    private let state = Mutex(State())

    init(limit: Int) { self.limit = limit }

    // MARK: Called by `URLSessionTransport`

    fileprivate func start(_ task: URLSessionDataTask, continuation: Completion) {
        let cancelled = state.withLock { s -> Bool in
            s.continuation = continuation
            s.task = task
            return s.cancelRequested
        }
        if cancelled {
            finish(throwing: URLError(.cancelled))
        } else {
            task.resume()
        }
    }

    fileprivate func cancel() {
        let task = state.withLock { s -> URLSessionDataTask? in
            s.cancelRequested = true
            return s.task
        }
        task?.cancel()
    }

    private func finish(throwing error: any Error) {
        let continuation = state.withLock { s -> Completion? in
            defer { s.continuation = nil }
            return s.continuation
        }
        continuation?.resume(throwing: error)
    }

    // MARK: URLSessionDataDelegate

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse else {
            state.withLock { $0.failure = URLError(.badServerResponse) }
            completionHandler(.cancel)
            return
        }
        // -1 when the length is not declared.
        let tooLarge = http.expectedContentLength > Int64(limit)
        state.withLock { s in
            s.response = http
            if tooLarge { Self.stopped(&s, status: http.statusCode, limit: limit) }
        }
        completionHandler(tooLarge ? .cancel : .allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let over = state.withLock { s -> Bool in
            if s.failure != nil || s.truncated { return false }
            if s.body.count + data.count > limit {
                Self.stopped(&s, status: s.response?.statusCode ?? 0, limit: limit)
                return true
            }
            s.body.append(data)
            return false
        }
        if over { dataTask.cancel() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let (continuation, result) = state.withLock { s -> (Completion?, Result<(Data, HTTPURLResponse), any Error>) in
            defer {
                s.continuation = nil
                s.body = Data()
            }
            let result: Result<(Data, HTTPURLResponse), any Error>
            if let failure = s.failure {
                result = .failure(failure)
            } else if s.truncated, let response = s.response {
                result = .success((s.body, response))
            } else if let error {
                result = .failure(error)
            } else if let response = s.response {
                result = .success((s.body, response))
            } else {
                result = .failure(URLError(.badServerResponse))
            }
            return (s.continuation, result)
        }
        continuation?.resume(with: result)
    }

    /// The transfer is being stopped for size: a failure for a 2xx body, a truncated error page otherwise.
    private static func stopped(_ s: inout State, status: Int, limit: Int) {
        if (200..<300).contains(status) {
            s.failure = SourceError.bodyOverLimit(limit)
        } else {
            s.truncated = true
        }
    }
}
