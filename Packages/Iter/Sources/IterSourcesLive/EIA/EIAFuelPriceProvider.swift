import Foundation
import IterModel
import IterSources
import os

/// EIA weekly retail fuel prices: regular and diesel from the RSS file, midgrade and premium from their keyless tables.
///
/// Fetched on demand only, from `prices(for:)`; there is no timer and no background refresh. Per file it keeps the latest
/// figure for each area and grade in `cache`, and answers with what it keeps after any failed fetch, so an area keeps its last
/// figure with that figure's week and publication date for as long as the cache holds it (the caller decides how old is too
/// old). It asks the network for a grade only when that grade's newest kept week is missing or the descriptor's `cacheTTL`
/// (7 days) old or more, counted from the week's Monday, and not within 6 hours of an unusable answer for that grade, nor within
/// 60 seconds of an attempt that got no answer. An answer that leaves a grade without a current week counts as unusable for
/// that grade, whatever it read: that spaces the tries between a week going stale on Monday and EIA publishing the next one on
/// Tuesday (Wednesday after a federal holiday). Each unusable answer leaves one log line naming the file and the error.
/// Whether the source is switched off is the container's to honour (it does not build a disabled source), as for every source.
public actor EIAFuelPriceProvider: FuelPriceProviding {
    /// The wait after an answer that arrived and was unusable: an HTTP error status, a body over the cap, a body that does not
    /// parse, or no current week.
    public static let retryAfterFailure: Duration = .seconds(6 * 3600)
    /// The wait after an attempt that got no answer: offline, a host that cannot be reached, a connection lost, any timeout (the
    /// transport cannot tell a timeout before connecting from one after), a failure with no HTTP status (a captive portal's
    /// certificate error), or a cancel from the system. Re-costing on every keystroke therefore asks nothing.
    public static let retryWhenOffline: Duration = .seconds(60)
    private static let log = Logger(subsystem: "com.dwjames.iter", category: "eia")

    public nonisolated let descriptor: SourceDescriptor
    private let http: any HTTPClient
    private let cache: any BlobCaching
    private let clock: any SourceClock
    /// Where a failure's one line goes: the log, or a test's list.
    private let report: @Sendable (String) -> Void
    /// The file being read now, as in `NOMADSEngine`: a second caller joins it instead of asking again, and a caller that goes
    /// away leaves it running, so every attempt is counted. A joiner takes that attempt's outcome even when it was for the
    /// file's other grade and asked nothing; its own grade is then tried on its next call.
    private var inFlight: [String: Task<[FuelPrice], Never>] = [:]
    /// The codes of failures with no HTTP status already logged in this launch (nil: an excerpt that is not a code). It holds at
    /// most 64: `SourceError.wrap` writes only a `URLError` code there, and Foundation names about fifty.
    private var noStatusLogged: Set<Int?> = []

    public init(http: any HTTPClient, cache: any BlobCaching, clock: any SourceClock = SystemSourceClock(),
                descriptor: SourceDescriptor = SourceCatalogue.eiaRetailFuel) {
        self.init(http: http, cache: cache, clock: clock, descriptor: descriptor,
                  report: { Self.log.notice("\($0, privacy: .public)") })
    }

    init(http: any HTTPClient, cache: any BlobCaching, clock: any SourceClock = SystemSourceClock(),
         descriptor: SourceDescriptor = SourceCatalogue.eiaRetailFuel, report: @escaping @Sendable (String) -> Void) {
        self.http = http
        self.cache = cache
        self.clock = clock
        self.descriptor = descriptor
        self.report = report
    }

    /// The file that serves `grade`.
    public static func url(for grade: FuelPriceGrade) -> URL {
        switch grade {
        case .regular, .diesel: URL(string: "https://www.eia.gov/petroleum/gasdiesel/includes/gas_diesel_rss.xml")!
        case .midgrade: URL(string: "https://www.eia.gov/dnav/pet/pet_pri_gnd_a_epmm_pte_dpgal_w.htm")!
        case .premium: URL(string: "https://www.eia.gov/dnav/pet/pet_pri_gnd_a_epmp_pte_dpgal_w.htm")!
        }
    }

    public func prices(for grade: FuelPriceGrade) async -> [FuelPrice] {
        let file = Self.url(for: grade).lastPathComponent
        if let running = inFlight[file] { return await running.value.filter { $0.grade == grade } }
        let task = Task { await self.attempt(for: grade) }
        inFlight[file] = task
        defer { inFlight[file] = nil }
        return await task.value.filter { $0.grade == grade }
    }

    /// Every figure kept for `grade`'s file, after asking EIA when `grade` is due. After an answer each grade of the file left
    /// without a current week is marked failed (6 hours); an attempt that got no answer marks the file offline (60 seconds).
    /// Only a cancel of this attempt's own task marks nothing. Nothing here cancels it today (a caller that goes away leaves it
    /// running), so today every ending leaves a wait; that branch is for a future caller that cancels the attempt, and its test
    /// pins it. A status the server sent is an answer; `.http` with status -1 means none arrived (`SourceError.wrap`).
    func attempt(for grade: FuelPriceGrade) async -> [FuelPrice] {
        let url = Self.url(for: grade)
        let file = url.lastPathComponent
        let kept = await cache.blob(for: key(file), maxAge: nil).flatMap { try? JSONDecoder().decode([FuelPrice].self, from: $0.data) } ?? []
        let lastFailure = await cache.blob(for: key(file, "failed-\(grade.rawValue)"), maxAge: nil)?.storedAt
        let lastOffline = await cache.blob(for: key(file, "offline"), maxAge: nil)?.storedAt
        let now = clock.now
        guard shouldFetch(newestWeek: Self.newestWeek(of: grade, in: kept), lastFailure: lastFailure, lastOffline: lastOffline, now: now)
        else { return kept }
        let grades = FuelPriceGrade.allCases.filter { Self.url(for: $0) == url }
        var fresh: [FuelPrice] = []
        do {
            let body = try await http.send(.get(url, from: descriptor)).body
            fresh = EIAMapping.prices(from: body, for: grade, fetchedAt: now)
            let missing = grades.filter { g in !fresh.contains { $0.grade == g } }.map(\.rawValue)
            if !missing.isEmpty { report("EIA \(file): no \(missing.joined(separator: ", ")) figures parsed") }
        } catch {
            let failure = SourceError.wrap(error)
            switch failure {
            case .cancelled where Task.isCancelled:
                return kept
            case .offline, .timedOut, .cancelled, .http(-1, _):
                if case .http(_, let excerpt) = failure { reportNoStatusOnce(file, excerpt) }
                await cache.storeBlob(Data(), for: key(file, "offline"), licence: descriptor.licence)
                return kept
            default:
                report(Self.failureLine(file, failure))
            }
        }
        let known = Self.merge(kept, fresh)
        if !fresh.isEmpty, let data = try? JSONEncoder().encode(known) {
            await cache.storeBlob(data, for: key(file), licence: descriptor.licence)
        }
        for g in grades where !isCurrent(Self.newestWeek(of: g, in: known), now: now) {
            await cache.storeBlob(Data(), for: key(file, "failed-\(g.rawValue)"), licence: descriptor.licence)
        }
        return known
    }

    /// A failure with no HTTP status leaves one line per launch for each distinct `URLError` code (`SourceError.wrap` writes the
    /// code as the excerpt), so a certificate failure leaves a trace and a captive portal not a line a minute.
    private func reportNoStatusOnce(_ file: String, _ excerpt: String?) {
        let code = excerpt.flatMap { Int($0) }
        guard noStatusLogged.count < 64, noStatusLogged.insert(code).inserted else { return }
        report("EIA \(file): no HTTP status" + (code.map { ", URLError \($0)" } ?? ""))
    }

    /// The newest week is less than `cacheTTL` (7 days) old at `now`: the next week is due at Monday 00:00:00 UTC.
    nonisolated func isCurrent(_ newestWeek: Date?, now: Date) -> Bool {
        newestWeek.map { now.timeIntervalSince($0) < descriptor.cacheTTL.timeInterval } ?? false
    }

    /// Ask the network only when the grade's newest week is missing or 7 days old or more, its last unusable answer, if any,
    /// is at least 6 hours ago, and the last attempt that got no answer, if any, at least 60 seconds ago.
    nonisolated func shouldFetch(newestWeek: Date?, lastFailure: Date?, lastOffline: Date?, now: Date) -> Bool {
        guard !isCurrent(newestWeek, now: now) else { return false }
        func waited(_ since: Date?, _ wait: Duration) -> Bool { since.map { now.timeIntervalSince($0) >= wait.timeInterval } ?? true }
        return waited(lastFailure, Self.retryAfterFailure) && waited(lastOffline, Self.retryWhenOffline)
    }

    /// The one line an unusable answer leaves: the file and the error as the layer describes it, which already says what it
    /// was (an over-cap body included). An HTTP error is logged by its status alone, never the excerpt of the body it carries.
    static func failureLine(_ file: String, _ error: SourceError) -> String {
        if case .http(let status, _) = error { return "EIA \(file): HTTP \(status)" }
        return "EIA \(file): \(error)"
    }

    static func newestWeek(of grade: FuelPriceGrade, in figures: [FuelPrice]) -> Date? {
        figures.filter { $0.grade == grade }.map(\.week).max()
    }

    /// The newer figure for each area and grade; on the same week the new file's wins.
    static func merge(_ old: [FuelPrice], _ new: [FuelPrice]) -> [FuelPrice] {
        let pairs = (old + new).map { ("\($0.area.rawValue) \($0.grade.rawValue)", $0) }
        return Array(Dictionary(pairs, uniquingKeysWith: { a, b in b.week >= a.week ? b : a }).values)
    }

    /// The file's figures, or with `bucket` one of its markers ("failed-<grade>", "offline").
    private func key(_ file: String, _ bucket: String = "") -> CacheKey {
        CacheKey(source: descriptor.id, kind: .fuelPrice, cell: file, bucket: bucket)
    }
}
