import Foundation
import IterModel
import IterSources

/// EIA weekly retail fuel prices: regular and diesel from the RSS file, midgrade and premium from their keyless tables.
///
/// Fetched on demand only, from `prices(for:)`; there is no timer and no background refresh. Per file it keeps the latest
/// figure for each area and grade in `cache`, and answers with what it keeps after any failed fetch, so an area keeps its last
/// figure with that figure's week and publication date for as long as the cache holds it (the caller decides how old is too
/// old). It asks the network for a grade only when that grade's newest kept week is missing or more than the descriptor's
/// `cacheTTL` (7 days) old, counted from the week's Monday, and not within 6 hours of a failed request for that grade, nor
/// within 60 seconds of an attempt that never reached a server. A request that leaves a grade without a current week counts as
/// failed for that grade, whatever it read: that spaces the tries between a week going stale on Monday and EIA publishing the
/// next one on Tuesday (Wednesday after a federal holiday). Whether the source is switched off is the container's to honour
/// (it does not build a disabled source), as for every source.
public actor EIAFuelPriceProvider: FuelPriceProviding {
    /// The wait after a request that reached a server and failed, or left the grade without a current week.
    public static let retryAfterFailure: Duration = .seconds(6 * 3600)
    /// The wait after an attempt that never reached a server, so re-costing on every keystroke while offline asks nothing.
    public static let retryWhenOffline: Duration = .seconds(60)

    public nonisolated let descriptor: SourceDescriptor
    private let http: any HTTPClient
    private let cache: any BlobCaching
    private let clock: any SourceClock
    /// The file being read now, as in `NOMADSEngine`: a second caller joins it instead of asking again, and a caller that goes
    /// away leaves it running, so every attempt is counted. A joiner takes that attempt's outcome even when it was for the
    /// file's other grade and asked nothing; its own grade is then tried on its next call.
    private var inFlight: [String: Task<[FuelPrice], Never>] = [:]

    public init(http: any HTTPClient, cache: any BlobCaching, clock: any SourceClock = SystemSourceClock(),
                descriptor: SourceDescriptor = SourceCatalogue.eiaRetailFuel) {
        self.http = http
        self.cache = cache
        self.clock = clock
        self.descriptor = descriptor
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

    /// Every figure kept for `grade`'s file, after asking EIA when `grade` is due. After a request each grade of the file left
    /// without a current week is marked failed; an attempt that never reached a server marks the file offline instead.
    private func attempt(for grade: FuelPriceGrade) async -> [FuelPrice] {
        let url = Self.url(for: grade)
        let file = url.lastPathComponent
        let kept = await cache.blob(for: key(file), maxAge: nil).flatMap { try? JSONDecoder().decode([FuelPrice].self, from: $0.data) } ?? []
        let lastFailure = await cache.blob(for: key(file, "failed-\(grade.rawValue)"), maxAge: nil)?.storedAt
        let lastOffline = await cache.blob(for: key(file, "offline"), maxAge: nil)?.storedAt
        let now = clock.now
        guard shouldFetch(newestWeek: Self.newestWeek(of: grade, in: kept), lastFailure: lastFailure, lastOffline: lastOffline, now: now)
        else { return kept }
        var fresh: [FuelPrice] = []
        do {
            let body = try await http.send(.get(url, from: descriptor)).body
            fresh = EIAMapping.prices(from: body, for: grade, fetchedAt: now)
        } catch {
            if SourceError.wrap(error) == .offline {
                await cache.storeBlob(Data(), for: key(file, "offline"), licence: descriptor.licence)
                return kept
            }
        }
        let known = Self.merge(kept, fresh)
        if !fresh.isEmpty, let data = try? JSONEncoder().encode(known) {
            await cache.storeBlob(data, for: key(file), licence: descriptor.licence)
        }
        for g in FuelPriceGrade.allCases where Self.url(for: g) == url && !isCurrent(Self.newestWeek(of: g, in: known), now: now) {
            await cache.storeBlob(Data(), for: key(file, "failed-\(g.rawValue)"), licence: descriptor.licence)
        }
        return known
    }

    /// The newest week is at most `cacheTTL` (7 days) old at `now`.
    nonisolated func isCurrent(_ newestWeek: Date?, now: Date) -> Bool {
        newestWeek.map { now.timeIntervalSince($0) <= descriptor.cacheTTL.timeInterval } ?? false
    }

    /// Ask the network only when the grade's newest week is missing or more than 7 days old, its last failed request, if any,
    /// is at least 6 hours ago, and the last attempt that found no server, if any, at least 60 seconds ago.
    nonisolated func shouldFetch(newestWeek: Date?, lastFailure: Date?, lastOffline: Date?, now: Date) -> Bool {
        guard !isCurrent(newestWeek, now: now) else { return false }
        func waited(_ since: Date?, _ wait: Duration) -> Bool { since.map { now.timeIntervalSince($0) >= wait.timeInterval } ?? true }
        return waited(lastFailure, Self.retryAfterFailure) && waited(lastOffline, Self.retryWhenOffline)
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
