import Foundation
import Synchronization
import Testing
import IterModel
@testable import IterSources

// MARK: A scripted server inside URLSession

/// What one test's fake server does. It is looked up by host, so tests running in parallel never share a script.
/// It records what happened, over every request it served, so a test can say whether the body was asked for and whether
/// the transfer was stopped.
private final class CapScript: Sendable {
    struct Record: Sendable {
        var requests: [URLRequest] = []
        /// Body chunks handed to URLSession.
        var chunksSent = 0
        /// A load began sending body bytes (it had not been told to stop first).
        var bodyStarted = false
        /// A load got `stopLoading` while chunks were still waiting to be sent (the client cancelled the transfer).
        var interrupted = false
        /// `stopLoading` was called at all (it is also called after a normal finish).
        var stopLoadingCalls = 0
        /// Loads whose sending loop has ended.
        var finishedLoads = 0
    }

    /// One request being served: its own stop signal, so an earlier load's stop never reaches a later one.
    final class Load: Sendable {
        let stopFlag = Mutex(false)
        let stopped = DispatchSemaphore(value: 0)
        func stop() {
            stopFlag.withLock { $0 = true }
            stopped.signal()
        }
    }

    let status: Int
    let headers: [String: String]
    let chunks: [Data]
    /// Pause after each chunk, to leave the client time to cancel.
    let pause: TimeInterval
    /// When set, send no body byte until the client has had this long to cancel after the head.
    let verdictWait: TimeInterval?
    let cacheStorage: URLCache.StoragePolicy
    private let record = Mutex(Record())

    init(status: Int = 200, headers: [String: String] = [:], chunks: [Data], pause: TimeInterval = 0,
         verdictWait: TimeInterval? = nil, cacheStorage: URLCache.StoragePolicy = .notAllowed) {
        self.status = status
        self.headers = headers
        self.chunks = chunks
        self.pause = pause
        self.verdictWait = verdictWait
        self.cacheStorage = cacheStorage
    }

    var snapshot: Record { record.withLock { $0 } }
    var requestCount: Int { record.withLock { $0.requests.count } }
    /// Every request that came in has been served to its end (sent, or stopped).
    var allLoadsEnded: Bool { record.withLock { $0.finishedLoads == $0.requests.count } }

    func noteRequest(_ r: URLRequest) { record.withLock { $0.requests.append(r) } }
    func noteStopLoading() { record.withLock { $0.stopLoadingCalls += 1 } }

    fileprivate func play(_ load: Load, on p: CapStubProtocol) {
        let url = p.request.url!
        // Every real server names a content type. Without one URLSession holds the response back until the first body bytes
        // have come (it sniffs them), which would hide whether a client could decide on the head alone.
        var fields = headers
        if fields["Content-Type"] == nil { fields["Content-Type"] = "application/octet-stream" }
        let head = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: fields)!
        p.client?.urlProtocol(p, didReceive: head, cacheStoragePolicy: cacheStorage)
        if let wait = verdictWait, load.stopped.wait(timeout: .now() + wait) == .success {
            record.withLock { $0.finishedLoads += 1 }
            return
        }
        record.withLock { $0.bodyStarted = true }
        var interrupted = false
        for chunk in chunks {
            if load.stopFlag.withLock({ $0 }) { interrupted = true; break }
            p.client?.urlProtocol(p, didLoad: chunk)
            record.withLock { $0.chunksSent += 1 }
            if pause > 0 { Thread.sleep(forTimeInterval: pause) }
        }
        if !interrupted { p.client?.urlProtocolDidFinishLoading(p) }
        record.withLock { r in
            if interrupted { r.interrupted = true }
            r.finishedLoads += 1
        }
    }
}

private struct Unchecked<T>: @unchecked Sendable { let value: T }

private final class CapStubProtocol: URLProtocol {
    private static let scripts = Mutex<[String: CapScript]>([:])

    static func register(_ script: CapScript, host: String) { scripts.withLock { $0[host] = script } }
    static func unregister(host: String) { scripts.withLock { $0[host] = nil } }
    static func script(for host: String?) -> CapScript? { host.flatMap { h in scripts.withLock { $0[h] } } }

    override class func canInit(with request: URLRequest) -> Bool { script(for: request.url?.host) != nil }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    /// The script and load this instance serves, taken when it starts so a later change to the host's script does not
    /// misdirect `stopLoading`.
    private let serving = Mutex<(script: CapScript, load: CapScript.Load)?>(nil)

    override func startLoading() {
        guard let script = Self.script(for: request.url?.host) else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        let load = CapScript.Load()
        serving.withLock { $0 = (script, load) }
        script.noteRequest(request)
        let me = Unchecked(value: self)
        DispatchQueue.global().async { script.play(load, on: me.value) }
    }

    override func stopLoading() {
        guard let (script, load) = serving.withLock({ $0 }) else { return }
        script.noteStopLoading()
        load.stop()
    }
}

// MARK: Helpers

/// A body of `count` bytes that is not all one value, so a short or shifted copy shows up as unequal.
private func pattern(_ count: Int) -> Data {
    Data((0..<count).map { UInt8(truncatingIfNeeded: ($0 &* 31) &+ ($0 >> 8)) })
}

private func split(_ data: Data, into size: Int) -> [Data] {
    stride(from: 0, to: data.count, by: size).map { data.subdata(in: $0..<min($0 + size, data.count)) }
}

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

private func policy(cap: Int?, retries: Int = 2, timeout: Duration = .seconds(20), conditional: Bool = true,
                    honourExpires: Bool = false) -> RequestPolicy {
    RequestPolicy(spacing: .zero, maxConcurrent: 4, timeout: timeout, maxRetries: retries, initialBackoff: .seconds(2),
                  conditional: conditional, honourExpires: honourExpires, maxBodyBytes: cap)
}

/// The real transport over the fake server: the same configuration as production, plus the stub protocol.
private func realTransport(cache: URLCache? = nil) -> URLSessionTransport {
    let config = URLSessionTransport.makeConfiguration()
    config.protocolClasses = [CapStubProtocol.self]
    if let cache {
        config.urlCache = cache
        config.requestCachePolicy = .useProtocolCachePolicy
    }
    return URLSessionTransport(configuration: config)
}

/// One test's server: a script on a host of its own, removed when the test ends.
private struct Server {
    let host = "cap-\(UUID().uuidString.lowercased()).example"
    let script: CapScript
    var url: URL { URL(string: "https://\(host)/file")! }

    init(_ script: CapScript) {
        self.script = script
        CapStubProtocol.register(script, host: host)
    }

    func stop() { CapStubProtocol.unregister(host: host) }

    func request(_ policy: RequestPolicy) -> SourceRequest {
        SourceRequest(url: url, source: "test", policy: policy)
    }
}

private func client(_ transport: any HTTPTransport, clock: ManualSourceClock = ManualSourceClock(now: t0)) -> SourceHTTP {
    SourceHTTP(transport: transport, clock: clock, userAgent: UserAgent(version: "1.2", contact: nil), jitter: { 1 })
}

private func waitUntilFinished(_ script: CapScript) async -> Bool {
    await eventually { script.allLoadsEnded }
}

// MARK: Tests

@Suite("SourceHTTP body cap")
struct SourceHTTPBodyCapTests {
    // The cap is a ceiling, inclusive: this many bytes pass, one more does not.

    @Test(arguments: [true, false]) func bodyUnderTheCapArrivesWhole(declaresLength: Bool) async throws {
        let body = pattern(600)
        let server = Server(CapScript(headers: declaresLength ? ["Content-Length": "600"] : [:], chunks: split(body, into: 200)))
        defer { server.stop() }
        let r = try await client(realTransport()).send(server.request(policy(cap: 1024)))
        #expect(r.status == 200)
        #expect(r.body == body)
    }

    @Test(arguments: [true, false]) func bodyOfExactlyTheCapArrivesWhole(declaresLength: Bool) async throws {
        let body = pattern(1024)
        let server = Server(CapScript(headers: declaresLength ? ["Content-Length": "1024"] : [:], chunks: split(body, into: 256)))
        defer { server.stop() }
        let r = try await client(realTransport()).send(server.request(policy(cap: 1024)))
        #expect(r.body == body)
        #expect(r.body.count == 1024)
    }

    @Test(arguments: [true, false]) func bodyOneByteOverTheCapFails(declaresLength: Bool) async throws {
        let body = pattern(1025)
        let server = Server(CapScript(headers: declaresLength ? ["Content-Length": "1025"] : [:], chunks: split(body, into: 256)))
        defer { server.stop() }
        await #expect(throws: SourceError.bodyOverLimit(1024)) {
            try await client(realTransport()).send(server.request(policy(cap: 1024)))
        }
    }

    @Test func declaredLengthOverTheCapFailsBeforeAnyBodyByteIsDelivered() async throws {
        // The server sends its head (`Content-Length: 100000`) and then holds the body back for up to 5 s. The call must
        // fail on the head alone: at the moment it throws, the server has not sent one body byte.
        let script = CapScript(headers: ["Content-Length": "100000"], chunks: split(pattern(100_000), into: 1000), verdictWait: 5)
        let server = Server(script)
        defer { server.stop() }
        await #expect(throws: SourceError.bodyOverLimit(1024)) {
            try await client(realTransport()).send(server.request(policy(cap: 1024)))
        }
        let seen = script.snapshot
        #expect(seen.requests.count == 1)
        #expect(seen.bodyStarted == false)
        #expect(seen.chunksSent == 0)
    }

    @Test func streamedBodyWithNoLengthIsCancelledNotJustDiscarded() async throws {
        // 64 chunks of 1 KiB, 5 ms apart: eight times the 8 KiB cap, so the cancel must land well before the last one.
        let script = CapScript(chunks: split(pattern(64 * 1024), into: 1024), pause: 0.005)
        let server = Server(script)
        defer { server.stop() }
        await #expect(throws: SourceError.bodyOverLimit(8 * 1024)) {
            try await client(realTransport()).send(server.request(policy(cap: 8 * 1024)))
        }
        #expect(await waitUntilFinished(script))
        let seen = script.snapshot
        #expect(seen.interrupted, "stopLoading must arrive while the server still had chunks to send")
        #expect(seen.stopLoadingCalls >= 1)
        #expect(seen.chunksSent < 64, "the server was allowed to send all \(seen.chunksSent) of 64 chunks")
    }

    // An over-cap body is too large again on the next try: no retry, and nothing is remembered.

    @Test func overCapFailureIsNotRetried() async throws {
        let script = CapScript(chunks: split(pattern(8 * 1024), into: 1024))
        let server = Server(script)
        defer { server.stop() }
        let clock = ManualSourceClock(now: t0)
        await #expect(throws: SourceError.bodyOverLimit(4 * 1024)) {
            try await client(realTransport(), clock: clock).send(server.request(policy(cap: 4 * 1024, retries: 2)))
        }
        #expect(script.requestCount == 1)
        #expect(clock.sleeps.isEmpty)
    }

    @Test func overCapFailureLeavesNothingRememberedOrCached() async throws {
        let cacheDir = FileManager.default.temporaryDirectory.appendingPathComponent("cap-cache-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: cacheDir) }
        let cache = URLCache(memoryCapacity: 1 << 20, diskCapacity: 1 << 22, directory: cacheDir)
        let headers = ["ETag": "\"v1\"", "Expires": HTTPDate.format(t0.addingTimeInterval(86_400)), "Cache-Control": "max-age=3600"]
        // Streamed slowly enough that the cancel lands before the server has sent the last chunk: a transfer that ran to its
        // end would be stored by URLSession's cache layer whatever the client then did with it.
        let big = CapScript(headers: headers, chunks: split(pattern(64 * 1024), into: 1024), pause: 0.005, cacheStorage: .allowed)
        let server = Server(big)
        defer { server.stop() }
        let http = client(realTransport(cache: cache))
        let p = policy(cap: 4 * 1024, conditional: true, honourExpires: true)

        await #expect(throws: SourceError.bodyOverLimit(4 * 1024)) { try await http.send(server.request(p)) }
        // The same request again goes to the network: nothing was memoised, so no `Expires` hit and no validators.
        await #expect(throws: SourceError.bodyOverLimit(4 * 1024)) { try await http.send(server.request(p)) }
        #expect(big.requestCount == 2)
        #expect(big.snapshot.requests.allSatisfy { $0.value(forHTTPHeaderField: "If-None-Match") == nil })
        #expect(big.snapshot.requests.allSatisfy { $0.value(forHTTPHeaderField: "If-Modified-Since") == nil })
        #expect(await waitUntilFinished(big))
        #expect(cache.cachedResponse(for: URLRequest(url: server.url)) == nil)
        #expect(cache.currentMemoryUsage == 0)

        // And the client is not left in a bad state: a small answer for the same URL arrives from the network.
        let small = pattern(100)
        let ok = CapScript(headers: ["Content-Length": "100"], chunks: [small])
        CapStubProtocol.register(ok, host: server.host)
        let r = try await http.send(server.request(p))
        #expect(r.body == small)
        #expect(r.fromMemo == false)
        #expect(ok.requestCount == 1)
    }

    @Test(arguments: [(404, 1), (503, 3)]) func aBodyOverTheCapOnAnErrorStatusKeepsTheStatusHandling(status: Int, requests: Int) async throws {
        // 404 is answered as 404; 503 is still retried (twice) and then answered as 503. The body only ever feeds an excerpt.
        let script = CapScript(status: status, headers: ["Content-Length": "8192"], chunks: split(pattern(8 * 1024), into: 1024))
        let server = Server(script)
        defer { server.stop() }
        let clock = ManualSourceClock(now: t0)
        do {
            _ = try await client(realTransport(), clock: clock).send(server.request(policy(cap: 1024, retries: 2)))
            Issue.record("expected a throw")
        } catch let e as SourceError {
            guard case .http(let s, _) = e else { Issue.record("wrong error \(e)"); return }
            #expect(s == status)
        }
        #expect(script.requestCount == requests)
    }

    @Test func overCapFailureIsNotClassedAsOffline() {
        let e = SourceError.bodyOverLimit(1024)
        #expect(SourceError.wrap(e) == e)
        #expect(e.noDataReason(source: "test") != .offline(lastGood: nil))
    }

    // Without a cap nothing changes.

    @Test func withoutACapALargeBodyArrivesWhole() async throws {
        let body = pattern(4 * 1024 * 1024)
        let server = Server(CapScript(chunks: split(body, into: 64 * 1024)))
        defer { server.stop() }
        let r = try await client(realTransport()).send(server.request(policy(cap: nil)))
        #expect(r.body.count == body.count)
        #expect(r.body == body)
    }

    // The cap does not take away cancelling and timing out.

    @Test func cancellingTheCallerStopsACappedTransfer() async throws {
        let script = CapScript(chunks: split(pattern(200 * 1024), into: 1024), pause: 0.005)
        let server = Server(script)
        defer { server.stop() }
        let http = client(realTransport())
        let request = server.request(policy(cap: 1 << 20))
        let task = Task { try await http.send(request) }
        #expect(await eventually { script.snapshot.chunksSent > 2 })
        task.cancel()
        do {
            _ = try await task.value
            Issue.record("expected a throw")
        } catch let e as SourceError {
            #expect(e == .cancelled)
        }
        #expect(await waitUntilFinished(script))
        #expect(script.snapshot.interrupted)
    }

    @Test func theTimeoutStillEndsACappedTransfer() async throws {
        let script = CapScript(chunks: split(pattern(200 * 1024), into: 1024), pause: 0.01)
        let server = Server(script)
        defer { server.stop() }
        await #expect(throws: SourceError.timedOut) {
            try await client(realTransport()).send(server.request(policy(cap: 1 << 20, retries: 0, timeout: .milliseconds(300))))
        }
        #expect(await waitUntilFinished(script))
        #expect(script.snapshot.interrupted)
    }

    // The transport seam.

    @Test func noCapCallsTheTransportExactlyAsBefore() async throws {
        let spy = SpyTransport(size: 3000)
        _ = try await client(spy).send(SourceRequest(url: URL(string: "https://a.example/x")!, source: "test", policy: policy(cap: nil)))
        #expect(spy.plainCalls == 1)
        #expect(spy.cappedCalls == 0)
    }

    @Test func aCapIsPassedDownToTheTransport() async throws {
        let spy = SpyTransport(size: 500)
        _ = try await client(spy).send(SourceRequest(url: URL(string: "https://a.example/x")!, source: "test", policy: policy(cap: 1000)))
        #expect(spy.plainCalls == 0)
        #expect(spy.cappedCalls == 1)
        #expect(spy.lastCap == 1000)
    }

    @Test func aTransportThatIgnoresTheCapStillGetsTheCheck() async throws {
        // A fake that only implements `data(for:)`: the protocol's default applies the cap to what came back.
        let big = FakeTransport(replies: [.status(200, body: String(repeating: "x", count: 2000))])
        await #expect(throws: SourceError.bodyOverLimit(1000)) {
            try await client(big).send(SourceRequest(url: URL(string: "https://a.example/x")!, source: "test", policy: policy(cap: 1000)))
        }
        #expect(big.callCount == 1)

        let exact = FakeTransport(replies: [.status(200, body: String(repeating: "x", count: 1000))])
        let r = try await client(exact).send(SourceRequest(url: URL(string: "https://a.example/x")!, source: "test", policy: policy(cap: 1000)))
        #expect(r.body.count == 1000)
    }

    @Test func theProductionTransportKeepsNothingOnDisk() {
        // The HTTP layer has no cache of its own: no URLCache, no cookies, no stored credentials.
        let config = URLSessionTransport.makeConfiguration()
        #expect(config.urlCache == nil)
        #expect(config.httpCookieStorage == nil)
        #expect(config.urlCredentialStorage == nil)
    }

    @Test func theDefaultPolicyHasNoCap() {
        #expect(RequestPolicy().maxBodyBytes == nil)
        #expect(RequestPolicy(maxBodyBytes: 5).maxBodyBytes == 5)
        #expect(RequestPolicy(maxBodyBytes: -3).maxBodyBytes == 0)
        #expect(RequestPolicy(maxBodyBytes: 5) != RequestPolicy())
    }
}

/// Counts which of the two transport calls `SourceHTTP` made.
private final class SpyTransport: HTTPTransport {
    private struct State { var plain = 0; var capped = 0; var cap: Int? }
    private let state = Mutex(State())
    private let size: Int
    init(size: Int) { self.size = size }
    var plainCalls: Int { state.withLock { $0.plain } }
    var cappedCalls: Int { state.withLock { $0.capped } }
    var lastCap: Int? { state.withLock { $0.cap } }

    private func reply(_ request: URLRequest) -> (Data, HTTPURLResponse) {
        (Data(count: size), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [:])!)
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        state.withLock { $0.plain += 1 }
        return reply(request)
    }

    func data(for request: URLRequest, maxBodyBytes: Int) async throws -> (Data, HTTPURLResponse) {
        state.withLock { $0.capped += 1; $0.cap = maxBodyBytes }
        return reply(request)
    }
}
