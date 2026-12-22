import Foundation
import Synchronization
import Testing
import IterModel
import IterSources
@testable import IterSourcesLive

// EIA weekly fuel prices, read from copies of the real files fetched 2026-12-21 and from hand-broken variants of them
// (Fixtures/EIA/README.md). No test touches the network.

enum EIAFixture {
    /// When the real files were fetched; the parsers read them as of then unless a test says otherwise.
    static let fetchedAt = w4ISODate("2026-12-21T23:09:17Z")
    /// The week in every real file: Monday 2026-12-14.
    static let week = w4ISODate("2026-12-14T00:00:00Z")
    /// The publication day every real file states: Tuesday 2026-12-15 (RSS `pubDate`, the tables' "Release Date").
    static let published = w4ISODate("2026-12-15T00:00:00Z")
    static let rss = "gas_diesel_rss.xml"
    static let midgradeTable = "pet_pri_gnd_a_epmm_pte_dpgal_w.htm"
    static let premiumTable = "pet_pri_gnd_a_epmp_pte_dpgal_w.htm"

    static func data(_ name: String) throws -> Data { try Fixtures.data("EIA/\(name)") }

    static func prices(_ name: String, _ grade: FuelPriceGrade, at date: Date = fetchedAt) throws -> [FuelPrice] {
        EIAMapping.prices(from: try data(name), for: grade, fetchedAt: date)
    }

    /// Area to thousandths for one grade; an area given twice shows as -1.
    static func table(_ prices: [FuelPrice], _ grade: FuelPriceGrade) -> [FuelPriceArea: Int] {
        Dictionary(prices.filter { $0.grade == grade }.map { ($0.area, $0.priceMilli) }, uniquingKeysWith: { _, _ in -1 })
    }

    // Read by hand from the files, week of 2026-12-14 (EIA-NOTES.md (d) gives the line of each).
    static let regular: [FuelPriceArea: Int] = [
        .us: 3393, .padd1: 3346, .padd1A: 3411, .padd1B: 3603, .padd1C: 3172, .padd2: 3130, .padd3: 2944, .padd4: 3098,
        .padd5: 4511, .westCoastLessCalifornia: 3916, .california: 5051, .colorado: 2988, .florida: 3261, .massachusetts: 3354,
        .minnesota: 3076, .newYork: 3601, .ohio: 2831, .texas: 2886, .washington: 4136,
    ]
    static let diesel: [FuelPriceArea: Int] = [
        .us: 5015, .padd1: 5155, .padd1A: 5636, .padd1B: 5675, .padd1C: 4913, .padd2: 4828, .padd3: 4713, .padd4: 4892,
        .padd5: 5894, .westCoastLessCalifornia: 5350, .california: 6522,
    ]
    static let midgrade: [FuelPriceArea: Int] = [
        .us: 4019, .padd1: 3882, .padd1A: 4119, .padd1B: 4144, .padd1C: 3676, .padd2: 3634, .padd3: 3465, .padd4: 3433,
        .padd5: 5035, .westCoastLessCalifornia: 4382, .california: 5390, .colorado: 3388, .florida: 3728, .massachusetts: 4028,
        .minnesota: 3460, .newYork: 4072, .ohio: 3430, .texas: 3412, .washington: 4472,
    ]
    static let premium: [FuelPriceArea: Int] = [
        .us: 4421, .padd1: 4261, .padd1A: 4461, .padd1B: 4460, .padd1C: 4062, .padd2: 4219, .padd3: 3830, .padd4: 3752,
        .padd5: 5208, .westCoastLessCalifornia: 4596, .california: 5536, .colorado: 3718, .florida: 4060, .massachusetts: 4412,
        .minnesota: 3980, .newYork: 4475, .ohio: 3983, .texas: 3767, .washington: 4683,
    ]
}

@Suite("EIA RSS: regular and diesel")
struct EIARSSTests {
    @Test func realFileGivesEveryAreaOfBothGradesForTheWeekOfDecember14() throws {
        let p = try EIAFixture.prices(EIAFixture.rss, .regular)
        #expect(EIAFixture.table(p, .regular) == EIAFixture.regular)
        #expect(EIAFixture.table(p, .diesel) == EIAFixture.diesel)
        #expect(p.count == 30)
        #expect(p.allSatisfy { $0.week == EIAFixture.week && $0.published == EIAFixture.published })
    }

    @Test func theNamedFigures() throws {
        let p = try EIAFixture.prices(EIAFixture.rss, .diesel)
        func milli(_ area: FuelPriceArea, _ grade: FuelPriceGrade) -> Int? {
            p.first(where: { $0.area == area && $0.grade == grade })?.priceMilli
        }
        #expect(milli(.us, .regular) == 3393)
        #expect(milli(.padd4, .regular) == 3098)
        #expect(milli(.colorado, .regular) == 2988)
        #expect(milli(.padd1B, .regular) == 3603)
        #expect(milli(.california, .diesel) == 6522)
        #expect(milli(.padd4, .diesel) == 4892)
        #expect(milli(.colorado, .diesel) == nil)       // diesel's only state series is California
    }

    @Test(arguments: ["rss-truncated.xml", "rss-non-utf8.xml", "rss-oversized.xml"])
    func damagedFileGivesNothing(_ name: String) throws {
        #expect(try EIAFixture.prices(name, .regular).isEmpty)
    }

    @Test(arguments: ["rss-price-zero.xml", "rss-price-999.xml", "rss-missing-row.xml"])
    func aBadRockyMountainLineLosesOnlyThatFigure(_ name: String) throws {
        let p = try EIAFixture.prices(name, .regular)
        var regular = EIAFixture.regular
        regular[.padd4] = nil
        #expect(EIAFixture.table(p, .regular) == regular)
        #expect(EIAFixture.table(p, .diesel) == EIAFixture.diesel)   // diesel PADD 4 is still its own 4.892
    }

    @Test func aCityNamedLikeAStateIsNeverTakenForIt() throws {
        // New York's state line gone and "New York City" renamed "New York": the city's 3.448 must not become the state's.
        let p = try EIAFixture.prices("rss-city-as-state.xml", .regular)
        var regular = EIAFixture.regular
        regular[.newYork] = nil
        #expect(EIAFixture.table(p, .regular) == regular)
        #expect(EIAFixture.table(p, .diesel) == EIAFixture.diesel)
    }

    @Test(arguments: [("rss-figure-na.xml", FuelPriceArea.padd4), ("rss-figure-dashes.xml", .florida), ("rss-figure-blank.xml", .colorado)])
    func aFigureThatIsNotAPriceLosesOnlyItsArea(_ name: String, _ area: FuelPriceArea) throws {
        let p = try EIAFixture.prices(name, .regular)
        var regular = EIAFixture.regular
        regular[area] = nil
        #expect(EIAFixture.table(p, .regular) == regular)
        #expect(EIAFixture.table(p, .diesel) == EIAFixture.diesel)
    }

    @Test func anUnknownHeadingDropsTheBlockItInterrupts() throws {
        let p = try EIAFixture.prices("rss-renamed-heading.xml", .regular)
        #expect(EIAFixture.table(p, .regular).isEmpty)
        #expect(EIAFixture.table(p, .diesel) == EIAFixture.diesel)
    }

    @Test func theSizeCapIsCheckedBeforeParsing() throws {
        let real = try EIAFixture.data(EIAFixture.rss)
        let atCap = real + Data(repeating: 0x20, count: EIAMapping.maxBodyBytes - real.count)
        #expect(EIAMapping.prices(from: atCap, for: .regular, fetchedAt: EIAFixture.fetchedAt).count == 30)
        #expect(EIAMapping.prices(from: atCap + Data([0x20]), for: .regular, fetchedAt: EIAFixture.fetchedAt).isEmpty)
        #expect(try EIAFixture.data("rss-oversized.xml").count == EIAMapping.maxBodyBytes + 1)
    }

    @Test func aWeekIsBelievedFromItsMondayThroughDay35() throws {
        let file = EIAFixture.rss
        #expect(try EIAFixture.prices(file, .regular, at: w4ISODate("2026-12-14T00:00:00Z")).count == 30)
        #expect(try EIAFixture.prices(file, .regular, at: w4ISODate("2027-01-18T23:59:59Z")).count == 30)   // the last second of day 35
        #expect(try EIAFixture.prices(file, .regular, at: w4ISODate("2027-01-19T00:00:00Z")).isEmpty)
        #expect(try EIAFixture.prices(file, .regular, at: w4ISODate("2026-12-13T23:59:59Z")).isEmpty)
    }
}

@Suite("EIA weekly tables: midgrade and premium")
struct EIATableTests {
    @Test func realTablesGiveEveryAreaForTheWeekOfDecember14() throws {
        let m = try EIAFixture.prices(EIAFixture.midgradeTable, .midgrade)
        let p = try EIAFixture.prices(EIAFixture.premiumTable, .premium)
        #expect(EIAFixture.table(m, .midgrade) == EIAFixture.midgrade)
        #expect(EIAFixture.table(p, .premium) == EIAFixture.premium)
        #expect(m.count == 19 && p.count == 19)
        #expect((m + p).allSatisfy { $0.week == EIAFixture.week && $0.published == EIAFixture.published })
    }

    @Test func aFileReadForAnotherGradeGivesNothing() throws {
        #expect(try EIAFixture.prices(EIAFixture.premiumTable, .midgrade).isEmpty)
        #expect(try EIAFixture.prices(EIAFixture.midgradeTable, .premium).isEmpty)
        #expect(try EIAFixture.prices(EIAFixture.rss, .midgrade).isEmpty)
        #expect(try EIAFixture.prices(EIAFixture.midgradeTable, .regular).isEmpty)
    }

    @Test(arguments: ["midgrade-truncated.htm", "midgrade-renamed-column.htm", "midgrade-extra-column.htm", "midgrade-non-utf8.htm"])
    func damagedTableGivesNothing(_ name: String) throws {
        #expect(try EIAFixture.prices(name, .midgrade).isEmpty)
    }

    @Test(arguments: ["midgrade-price-zero.htm", "midgrade-price-999.htm", "midgrade-missing-row.htm", "midgrade-extra-cell-padd4.htm"])
    func aBadRockyMountainRowLosesOnlyThatFigure(_ name: String) throws {
        let p = try EIAFixture.prices(name, .midgrade)
        var expected = EIAFixture.midgrade
        expected[.padd4] = nil
        #expect(EIAFixture.table(p, .midgrade) == expected)
    }
}

@Suite("EIA prices, weeks and names")
struct EIAFieldTests {
    @Test func pricesAreDollarsWithThreeDecimalsInASaneRange() {
        #expect(EIAMapping.milli("3.098") == 3098)
        #expect(EIAMapping.milli("0.500") == 500)
        #expect(EIAMapping.milli("20.000") == 20_000)
        for bad in ["0.499", "20.001", "0.000", "999.000", "3.1", "3.0980", "+3.098", "3,098", "3", ""] {
            #expect(EIAMapping.milli(Substring(bad)) == nil, "\(bad)")
        }
    }

    @Test func weeksAreRealMondaysWrittenMMDDYY() {
        #expect(EIAMapping.monday("12/14/26") == EIAFixture.week)
        for bad in ["12/15/26", "02/30/26", "13/01/26", "1/4/27", "12/14/2026", "Week 6", ""] {
            #expect(EIAMapping.monday(Substring(bad)) == nil, "\(bad)")
        }
    }

    @Test func publicationDatesAreTheFilesOwnAndPlausible() {
        #expect(EIAMapping.pubDate("Tue, 15 Dec 2026 08:38:15 EST") == EIAFixture.published)
        #expect(EIAMapping.pubDate("Tue, 5 Jan 2027 08:38:15 EST") == w4ISODate("2027-01-05T00:00:00Z"))
        for bad in ["Wed, 15 Dec 2026 08:38:15 EST", "Tue, 15 Dec 2026", "Tue, 15 Dex 2026 08:38:15 EST", "Tue, 15 Dec 26 08:38:15 EST",
                    "Tue, 31 Feb 2026 08:38:15 EST", "Tue,  15 Dec 2026 08:38:15", ""] {
            #expect(EIAMapping.pubDate(Substring(bad)) == nil, "\(bad)")
        }
        let monday = EIAFixture.week
        #expect(EIAMapping.isPlausible(published: monday, week: monday))
        #expect(!EIAMapping.isPlausible(published: monday.addingTimeInterval(-1), week: monday))
        #expect(EIAMapping.isPlausible(published: monday.addingTimeInterval(10 * 86_400), week: monday))
        #expect(!EIAMapping.isPlausible(published: monday.addingTimeInterval(10 * 86_400 + 1), week: monday))
    }

    @Test(arguments: [("rss-pubdate-wrong-weekday.xml", FuelPriceGrade.regular, 30), ("rss-pubdate-late.xml", .regular, 30),
                      ("midgrade-release-date-garbled.htm", .midgrade, 19), ("midgrade-release-date-early.htm", .midgrade, 19)])
    func aBadPublicationDateIsNilAndThePricesStand(_ name: String, _ grade: FuelPriceGrade, _ count: Int) throws {
        let p = try EIAFixture.prices(name, grade)
        #expect(p.count == count)
        #expect(p.allSatisfy { $0.published == nil && $0.week == EIAFixture.week })
        #expect(EIAFixture.table(p, grade) == (grade == .regular ? EIAFixture.regular : EIAFixture.midgrade))
    }

    /// The written list the cost code's chain is checked against (EIA-NOTES.md): per grade, the exact set of areas each real
    /// file gives, and each area's name as EIA writes it, in the RSS exactly and inside the tables' row label.
    @Test func areasAndNamesInTheRealFiles() throws {
        let gasoline: Set = ["us", "padd1", "padd1A", "padd1B", "padd1C", "padd2", "padd3", "padd4", "padd5", "westCoastLessCalifornia",
                             "CA", "CO", "FL", "MA", "MN", "NY", "OH", "TX", "WA"]
        let diesel: Set = ["us", "padd1", "padd1A", "padd1B", "padd1C", "padd2", "padd3", "padd4", "padd5", "westCoastLessCalifornia", "CA"]
        let rss = try EIAFixture.prices(EIAFixture.rss, .regular)
        let midgrade = try EIAFixture.prices(EIAFixture.midgradeTable, .midgrade)
        let premium = try EIAFixture.prices(EIAFixture.premiumTable, .premium)
        func areas(_ p: [FuelPrice], _ grade: FuelPriceGrade) -> Set<String> { Set(p.filter { $0.grade == grade }.map(\.area.rawValue)) }
        #expect(areas(rss, .regular) == gasoline)
        #expect(areas(rss, .diesel) == diesel)
        #expect(areas(midgrade, .midgrade) == gasoline)
        #expect(areas(premium, .premium) == gasoline)

        // The RSS is read by `name`, so every area above came from a line labelled with its name, character for character.
        let names: [FuelPriceArea: String] = [
            .us: "U.S.", .padd1: "East Coast", .padd1A: "New England", .padd1B: "Central Atlantic", .padd1C: "Lower Atlantic",
            .padd2: "Midwest", .padd3: "Gulf Coast", .padd4: "Rocky Mountain", .padd5: "West Coast",
            .westCoastLessCalifornia: "West Coast less California", .california: "California", .colorado: "Colorado",
            .florida: "Florida", .massachusetts: "Massachusetts", .minnesota: "Minnesota", .newYork: "New York", .ohio: "Ohio",
            .texas: "Texas", .washington: "Washington",
        ]
        #expect(Dictionary(uniqueKeysWithValues: FuelPriceArea.allCases.map { ($0, $0.name) }) == names)
        let tableLabels: [FuelPriceArea: String] = [
            .us: "<B>U.S.<B>", .padd1: "East Coast (PADD1)", .padd1A: "New England (PADD 1A)", .padd1B: "Central Atlantic (PADD 1B)",
            .padd1C: "Lower Atlantic (PADD 1C)", .padd2: "Midwest (PADD 2)", .padd3: "Gulf Coast (PADD 3)",
            .padd4: "Rocky Mountain (PADD 4)", .padd5: "West Coast (PADD 5)", .westCoastLessCalifornia: "West Coast less California",
            .california: "California", .colorado: "Colorado", .florida: "Florida", .massachusetts: "Massachusetts",
            .minnesota: "Minnesota", .newYork: "New York", .ohio: "Ohio", .texas: "Texas", .washington: "Washington",
        ]
        for file in [EIAFixture.midgradeTable, EIAFixture.premiumTable] {
            let text = String(decoding: try EIAFixture.data(file), as: UTF8.self)
            for (area, label) in tableLabels {
                #expect(text.contains("<td class=\"DataStub1\">\(label)</td>"), "\(file) \(label)")
                #expect(label.contains(area.name))
            }
        }
    }

    @Test func rawStringsAreTheContractWithIterCosts() {
        #expect(FuelPriceArea.allCases.map(\.rawValue) == [
            "us", "padd1", "padd1A", "padd1B", "padd1C", "padd2", "padd3", "padd4", "padd5", "westCoastLessCalifornia",
            "CA", "CO", "FL", "MA", "MN", "NY", "OH", "TX", "WA",
        ])
        #expect(FuelPriceGrade.allCases.map(\.rawValue) == ["regular", "midgrade", "premium", "diesel"])
    }

    @Test func registration() {
        let d = SourceCatalogue.eiaRetailFuel
        #expect(d.kinds == [.fuelPrice] && d.tier == .government)
        #expect(d.licence == LicenceTag(key: LicenceKey.eia, mayStore: true))
        #expect(d.cacheTTL == .seconds(7 * 86_400))
        #expect(d.policy.maxRetries == 0)
        #expect(d.policy.maxBodyBytes == 131_072 && d.policy.maxBodyBytes == EIAMapping.maxBodyBytes)
        #expect(d.termsURL == URL(string: "https://www.eia.gov/about/copyrights_reuse.php"))
        #expect(Attribution.text(for: LicenceKey.eia)?.short == "Source: U.S. Energy Information Administration")
    }
}

@Suite("EIA fuel price provider")
struct EIAProviderTests {
    /// After the 12-15 release: the week of 12-14 is current.
    static let tuesday = w4ISODate("2026-12-15T16:00:00Z")

    /// The registered descriptor with five minutes for each attempt instead of 20 seconds; everything else as registered, the size
    /// cap too. The real `SourceHTTP` races every attempt against a real timer of the policy's timeout. Five minutes is far above
    /// any scheduling delay a loaded machine adds, so that timer does not beat a transport that answers at once. It still bounds a
    /// stalled attempt: a provider's attempt runs in a task of its own that the test's cancel never reaches, so a test's time
    /// limit cannot end it, and this timer does, five minutes after the attempt began.
    static let unhurried: SourceDescriptor = {
        var descriptor = SourceCatalogue.eiaRetailFuel
        descriptor.policy.timeout = .seconds(300)
        return descriptor
    }()

    struct Rig {
        let http = StubHTTPClient()
        let clock: ManualSourceClock
        let lines = EIALogLines()
        /// Between the provider and `http` when the rig `holds`: each request waits there until the test releases it. Without
        /// `holds` it is not in the provider's path and nothing reaches it (its `untilHeld` would wait out the time limit).
        let gate: EIARequestGate
        let provider: EIAFuelPriceProvider

        init(at now: Date, holds: Bool = false) {
            clock = ManualSourceClock(now: now)
            gate = EIARequestGate(answeringFrom: http)
            let client: any HTTPClient
            if holds { client = gate } else { client = http }
            provider = EIAFuelPriceProvider(http: client, cache: InMemoryBlobCache(clock: clock), clock: clock,
                                            report: { [lines] in lines.append($0) })
        }
    }

    @Test func theFetchRuleAtItsBoundaries() {
        let p = EIAFuelPriceProvider(http: StubHTTPClient(), cache: InMemoryBlobCache())
        #expect(p.descriptor == SourceCatalogue.eiaRetailFuel)                                  // the app's init
        #expect(Rig(at: Self.tuesday).provider.descriptor == SourceCatalogue.eiaRetailFuel)     // the init with a report
        let monday = EIAFixture.week, failed = Self.tuesday
        #expect(p.shouldFetch(newestWeek: nil, lastFailure: nil, lastOffline: nil, now: failed))
        #expect(!p.shouldFetch(newestWeek: monday, lastFailure: nil, lastOffline: nil, now: monday.addingTimeInterval(7 * 86_400 - 1)))
        #expect(p.shouldFetch(newestWeek: monday, lastFailure: nil, lastOffline: nil, now: monday.addingTimeInterval(7 * 86_400)))
        #expect(!p.shouldFetch(newestWeek: nil, lastFailure: failed, lastOffline: nil, now: failed.addingTimeInterval(6 * 3600 - 1)))
        #expect(p.shouldFetch(newestWeek: nil, lastFailure: failed, lastOffline: nil, now: failed.addingTimeInterval(6 * 3600)))
        #expect(!p.shouldFetch(newestWeek: nil, lastFailure: nil, lastOffline: failed, now: failed.addingTimeInterval(59)))
        #expect(p.shouldFetch(newestWeek: nil, lastFailure: nil, lastOffline: failed, now: failed.addingTimeInterval(60)))
        #expect(!p.shouldFetch(newestWeek: monday, lastFailure: nil, lastOffline: nil, now: failed))
    }

    @Test func oneRequestServesRegularAndDieselWhileTheWeekIsCurrent() async throws {
        let r = Rig(at: Self.tuesday)
        r.http.on(urlContaining: EIAFixture.rss, reply: .ok(try EIAFixture.data(EIAFixture.rss)))
        let regular = await r.provider.prices(for: .regular)
        let diesel = await r.provider.prices(for: .diesel)
        #expect(EIAFixture.table(regular, .regular) == EIAFixture.regular && regular.allSatisfy { $0.grade == .regular })
        #expect(EIAFixture.table(diesel, .diesel) == EIAFixture.diesel && diesel.allSatisfy { $0.grade == .diesel })
        #expect(r.http.requests.map(\.url) == [EIAFuelPriceProvider.url(for: .regular)])
        #expect(r.http.requests.map(\.method) == ["GET"])
    }

    @Test func aNewerWeekIsDueAtMondayMidnightUTC() async throws {
        let r = Rig(at: Self.tuesday)
        r.http.on(urlContaining: EIAFixture.rss, reply: .ok(try EIAFixture.data(EIAFixture.rss)))
        _ = await r.provider.prices(for: .regular)
        r.clock.set(w4ISODate("2026-12-20T23:59:59Z"))
        #expect(await r.provider.prices(for: .regular).count == 19)
        #expect(r.http.requests.count == 1)
        r.clock.set(w4ISODate("2026-12-21T00:00:00Z"))
        #expect(await r.provider.prices(for: .regular).count == 19)
        #expect(r.http.requests.count == 2)
    }

    @Test func afterAFailureTheNextAttemptWaitsSixHours() async throws {
        let r = Rig(at: Self.tuesday)
        r.http.on(urlContaining: EIAFixture.rss, reply: .status(503), .ok(try EIAFixture.data(EIAFixture.rss)))
        #expect(await r.provider.prices(for: .regular).isEmpty)
        r.clock.advance(by: .seconds(6 * 3600 - 1))
        #expect(await r.provider.prices(for: .regular).isEmpty)
        #expect(r.http.requests.count == 1)
        r.clock.advance(by: .seconds(1))
        #expect(await r.provider.prices(for: .regular).count == 19)
        #expect(r.http.requests.count == 2)
    }

    @Test func aFailedRefetchKeepsAnsweringWithTheLastWeekAndItsDates() async throws {
        let r = Rig(at: Self.tuesday)
        r.http.on(urlContaining: EIAFixture.rss, reply: .ok(try EIAFixture.data(EIAFixture.rss)), .status(503))
        let first = await r.provider.prices(for: .regular)
        #expect(first.count == 19 && first.allSatisfy { $0.week == EIAFixture.week && $0.published == EIAFixture.published })
        r.clock.set(w4ISODate("2026-12-21T00:00:01Z"))                    // more than 7 days after the Monday: refetch, 503
        let afterFailure = await r.provider.prices(for: .regular)
        #expect(Set(afterFailure) == Set(first) && r.http.requests.count == 2)
        r.clock.advance(by: .seconds(6 * 3600 - 1))                         // inside the 6 hours: no request
        let inside = await r.provider.prices(for: .regular)
        #expect(Set(inside) == Set(first) && r.http.requests.count == 2)
        r.clock.advance(by: .seconds(1))                                    // 6 hours on: one more try, 503 again
        let after = await r.provider.prices(for: .regular)
        #expect(Set(after) == Set(first) && r.http.requests.count == 3)
    }

    @Test func aFetchThatLeavesNoCurrentWeekCountsAsFailed() async throws {
        // Monday evening: the week of 12-14 is already more than 7 days old and the next is not out until Tuesday.
        let r = Rig(at: EIAFixture.fetchedAt)
        r.http.on(urlContaining: EIAFixture.rss, reply: .ok(try EIAFixture.data(EIAFixture.rss)))
        #expect(await r.provider.prices(for: .regular).count == 19)
        #expect(await r.provider.prices(for: .diesel).count == 11)
        #expect(r.http.requests.count == 1)
        r.clock.advance(by: .seconds(6 * 3600))
        _ = await r.provider.prices(for: .regular)
        #expect(r.http.requests.count == 2)
    }

    @Test(.timeLimit(.minutes(5))) func twoCallersAtOnceMakeOneAttempt() async throws {
        // The first caller's request is held, and the week goes stale while it is: a caller that came after the attempt ended
        // would find no current week and ask again. The second caller reaches the provider before the answer is released, so one
        // request means it joined the first caller's attempt.
        let r = Rig(at: Self.tuesday, holds: true)
        r.http.on(urlContaining: EIAFixture.rss, reply: .ok(try EIAFixture.data(EIAFixture.rss)))
        let provider = r.provider, gate = r.gate
        let first = Task { await provider.prices(for: .regular) }
        await gate.untilHeld()
        r.clock.set(w4ISODate("2026-12-22T16:00:00Z"))                         // the attempt read the time before it asked
        let second = Task { await gate.arriveAndAsk(provider, for: .diesel) }
        await gate.untilArrived()
        gate.release()
        let regular = await gate.result(of: first)
        let diesel = await gate.result(of: second)                             // the diesel figures of the first caller's attempt
        #expect(regular.count == 19 && diesel.count == 11 && r.http.requests.count == 1)
    }

    @Test(.timeLimit(.minutes(5))) func aCallerThatGoesAwayLeavesTheAttemptToFinishAndCount() async throws {
        // The leaving caller starts the attempt and its request is held; the staying caller joins it; only then does the leaving
        // caller go away, and only then is the answer released. Had going away cancelled the attempt, its held request would have
        // gone on cancelled, been answered as a cancelled request is, and left no wait, so the later caller would ask again.
        let r = Rig(at: Self.tuesday, holds: true)
        r.http.on({ _ in Task.isCancelled }, reply: .error(.cancelled))       // what a request from a cancelled caller would get
        r.http.on(urlContaining: EIAFixture.rss, reply: .status(503))
        let provider = r.provider, gate = r.gate
        let leaving = Task { await EIARequestGate.$caller.withValue("leaving") { await provider.prices(for: .regular) } }
        await gate.untilHeld()
        let staying = Task { await EIARequestGate.$caller.withValue("staying") { await gate.arriveAndAsk(provider, for: .regular) } }
        await gate.untilArrived()
        leaving.cancel()
        gate.release()
        let stayed = await gate.result(of: staying)
        let left = await gate.result(of: leaving)
        let later = await provider.prices(for: .diesel)                        // the 503 was counted for both grades
        #expect(gate.callers == ["leaving"])                                   // the one request was the leaving caller's attempt
        #expect(stayed.isEmpty && left.isEmpty && later.isEmpty && r.http.requests.count == 1)
        #expect(r.lines.all == ["EIA gas_diesel_rss.xml: HTTP 503"])
    }

    @Test func eachRSSGradeIsCurrentOnItsOwn() async throws {
        let r = Rig(at: Self.tuesday)
        r.http.on(urlContaining: EIAFixture.rss,
                  reply: .ok(try EIAFixture.data(EIAFixture.rss)), .ok(try EIAFixture.data("rss-next-week-regular-broken.xml")))
        _ = await r.provider.prices(for: .regular)
        r.clock.set(w4ISODate("2026-12-22T16:00:00Z"))                         // both weeks stale; the new file's regular block is broken
        let regular = await r.provider.prices(for: .regular)
        let diesel = await r.provider.prices(for: .diesel)
        #expect(regular.count == 19 && regular.allSatisfy { $0.week == EIAFixture.week })
        #expect(diesel.count == 11 && diesel.allSatisfy { $0.week == w4ISODate("2026-12-21T00:00:00Z") })
        #expect(r.http.requests.count == 2)
        r.clock.advance(by: .seconds(6 * 3600 - 1))
        _ = await r.provider.prices(for: .regular)
        _ = await r.provider.prices(for: .diesel)
        #expect(r.http.requests.count == 2)
        r.clock.advance(by: .seconds(1))                                       // regular failed: tried again after 6 hours
        _ = await r.provider.prices(for: .regular)
        #expect(r.http.requests.count == 3)
    }

    @Test func offlineWaitsAMinuteAndAServerFailureThenSixHours() async throws {
        let r = Rig(at: Self.tuesday)
        r.http.on(urlContaining: EIAFixture.rss, reply: .error(.offline), .status(503), .ok(try EIAFixture.data(EIAFixture.rss)))
        let offline = await r.provider.prices(for: .regular)
        r.clock.advance(by: .seconds(59))
        let at59 = await r.provider.prices(for: .regular)
        #expect(offline.isEmpty && at59.isEmpty && r.http.requests.count == 1)
        r.clock.advance(by: .seconds(1))
        let at60 = await r.provider.prices(for: .regular)                     // reaches the server: 503
        #expect(at60.isEmpty && r.http.requests.count == 2)
        r.clock.advance(by: .seconds(6 * 3600 - 1))
        let inside = await r.provider.prices(for: .regular)
        #expect(inside.isEmpty && r.http.requests.count == 2)
        r.clock.advance(by: .seconds(1))
        let after = await r.provider.prices(for: .regular)
        #expect(after.count == 19 && r.http.requests.count == 3)
    }

    @Test func aTimeoutWaitsAMinute() async throws {
        // Before or after connecting: the transport throws the same timeout, and no answer arrived.
        let r = Rig(at: Self.tuesday)
        r.http.on(urlContaining: EIAFixture.rss, reply: .error(.timedOut), .ok(try EIAFixture.data(EIAFixture.rss)))
        let timedOut = await r.provider.prices(for: .regular)
        r.clock.advance(by: .seconds(59))
        let at59 = await r.provider.prices(for: .regular)
        #expect(timedOut.isEmpty && at59.isEmpty && r.http.requests.count == 1)
        r.clock.advance(by: .seconds(1))
        let at60 = await r.provider.prices(for: .regular)
        #expect(at60.count == 19 && r.http.requests.count == 2 && r.lines.all.isEmpty)
    }

    @Test func aCancelOfTheAttemptItselfLeavesNoWait() async throws {
        // Nothing in the provider cancels its attempt today; this pins the branch kept for a caller that will.
        let r = Rig(at: Self.tuesday)
        r.http.on({ _ in Task.isCancelled }, reply: .error(.cancelled))       // what a request from a cancelled task gets
        r.http.on(urlContaining: EIAFixture.rss, reply: .ok(try EIAFixture.data(EIAFixture.rss)))
        let provider = r.provider
        let cancelled = await Task {
            withUnsafeCurrentTask { $0?.cancel() }                            // cancelled before it asks, so always the same path
            return await provider.attempt(for: .regular)
        }.value
        let next = await provider.prices(for: .regular)                       // at once, no time passed
        #expect(cancelled.isEmpty && next.count == 19 && r.http.requests.count == 2 && r.lines.all.isEmpty)
    }

    @Test func aCancelFromTheSystemWaitsAMinute() async throws {
        // A cancel the provider did not ask for (an authentication challenge the session cancels, a limiter waiter dropped) is
        // no answer: re-costing on every keystroke while it keeps happening asks at most once a minute.
        let r = Rig(at: Self.tuesday)
        r.http.on(urlContaining: EIAFixture.rss, reply: .error(.cancelled))
        for _ in 0..<5 { _ = await r.provider.prices(for: .regular) }
        r.clock.advance(by: .seconds(59))
        for _ in 0..<5 { _ = await r.provider.prices(for: .regular) }
        #expect(r.http.requests.count == 1)
        r.clock.advance(by: .seconds(1))
        for _ in 0..<5 { _ = await r.provider.prices(for: .regular) }
        #expect(r.http.requests.count == 2 && r.lines.all.isEmpty)
    }

    @Test func aFailureWithNoStatusWaitsAMinuteAndAStatusSixHours() async throws {
        // `SourceError.wrap` turns a URLError with no HTTP status (a captive portal's certificate failure, -1200) into
        // `.http(status: -1)`: no answer arrived. A status EIA's server sent is an answer.
        let r = Rig(at: Self.tuesday)
        r.http.on(urlContaining: EIAFixture.rss,
                  reply: .error(.http(status: -1, excerpt: "-1200")), .status(503), .ok(try EIAFixture.data(EIAFixture.rss)))
        let noStatus = await r.provider.prices(for: .regular)
        r.clock.advance(by: .seconds(59))
        let at59 = await r.provider.prices(for: .regular)
        #expect(noStatus.isEmpty && at59.isEmpty && r.http.requests.count == 1)
        r.clock.advance(by: .seconds(1))
        let at60 = await r.provider.prices(for: .regular)                     // the server answers 503
        r.clock.advance(by: .seconds(6 * 3600 - 1))
        let inside = await r.provider.prices(for: .regular)
        #expect(at60.isEmpty && inside.isEmpty && r.http.requests.count == 2)
        r.clock.advance(by: .seconds(1))
        let after = await r.provider.prices(for: .regular)
        #expect(after.count == 19 && r.http.requests.count == 3)
        #expect(r.lines.all == ["EIA gas_diesel_rss.xml: no HTTP status, URLError -1200", "EIA gas_diesel_rss.xml: HTTP 503"])
    }

    @Test func aFailureWithNoStatusIsLoggedOncePerCodePerLaunch() async throws {
        // A captive portal fails the same way a minute apart: one line per distinct code, not one per attempt. A status the
        // server sent is logged every time it is the answer.
        let r = Rig(at: Self.tuesday)
        func noStatus(_ excerpt: String?) -> StubHTTPClient.Reply { .error(.http(status: -1, excerpt: excerpt)) }
        r.http.on(urlContaining: EIAFixture.rss,
                  reply: noStatus("-1200"), noStatus("-1200"), noStatus("-1202"), noStatus("not a code"), noStatus(nil), .status(503), .status(503))
        for _ in 0..<5 {                                                      // five failures with no status, a minute apart
            _ = await r.provider.prices(for: .regular)
            r.clock.advance(by: .seconds(60))
        }
        _ = await r.provider.prices(for: .regular)                            // 503
        r.clock.advance(by: .seconds(6 * 3600))
        _ = await r.provider.prices(for: .regular)                            // 503 again
        #expect(r.http.requests.count == 7)
        #expect(r.lines.all == [
            "EIA gas_diesel_rss.xml: no HTTP status, URLError -1200",
            "EIA gas_diesel_rss.xml: no HTTP status, URLError -1202",
            "EIA gas_diesel_rss.xml: no HTTP status",
            "EIA gas_diesel_rss.xml: HTTP 503",
            "EIA gas_diesel_rss.xml: HTTP 503",
        ])
    }

    @Test func eachUnusableAnswerLeavesOneLineNamingTheFileAndTheKind() async throws {
        let r = Rig(at: w4ISODate("2026-12-22T16:00:00Z"))
        r.http.on(urlContaining: EIAFixture.rss,
                  reply: .status(503), .ok(try EIAFixture.data("rss-next-week-regular-broken.xml")), .status(429), .error(.timedOut),
                  .ok(try EIAFixture.data("rss-truncated.xml")))
        r.http.on(urlContaining: "_epmm_", reply: .ok(try EIAFixture.data("midgrade-truncated.htm")))
        _ = await r.provider.prices(for: .regular)                            // HTTP 503
        r.clock.advance(by: .seconds(6 * 3600))
        _ = await r.provider.prices(for: .regular)                            // a 200 whose regular block does not parse; diesel does
        r.clock.advance(by: .seconds(6 * 3600))
        _ = await r.provider.prices(for: .regular)                            // 429: an answer, so the 6 hours
        r.clock.advance(by: .seconds(6 * 3600 - 1))
        _ = await r.provider.prices(for: .regular)
        #expect(r.http.requests.count == 3)
        r.clock.advance(by: .seconds(1))
        _ = await r.provider.prices(for: .regular)                            // a timeout: no answer, no line
        r.clock.advance(by: .seconds(60))
        _ = await r.provider.prices(for: .regular)                            // a 200 cut short: one line for both grades
        _ = await r.provider.prices(for: .midgrade)                           // a 200 cut short
        #expect(r.http.requests.count == 6)
        #expect(r.lines.all == [
            "EIA gas_diesel_rss.xml: HTTP 503",
            "EIA gas_diesel_rss.xml: no regular figures parsed",
            "EIA gas_diesel_rss.xml: rate limited",
            "EIA gas_diesel_rss.xml: no regular, diesel figures parsed",
            "EIA pet_pri_gnd_a_epmm_pte_dpgal_w.htm: no midgrade figures parsed",
        ])
    }

    @Test(.timeLimit(.minutes(5))) func aBodyOverTheCapIsUnusableAndWaitsSixHours() async throws {
        // Through the real `SourceHTTP` and the registered cap. `RecordingTransport` implements only `data(for:)`, so the layer's
        // own capped default (`HTTPTransport.data(for:maxBodyBytes:)`) refuses the 131,073-byte file with the layer's own error.
        // Each attempt has five minutes to answer (`unhurried`), so the layer's real timer does not end one before that refusal.
        let oversized = try EIAFixture.data("rss-oversized.xml")
        let clock = ManualSourceClock(now: Self.tuesday)
        let probe = SourceHTTP(transport: RecordingTransport(body: oversized), clock: clock, userAgent: .current, jitter: { 1 })
        await #expect(throws: SourceError.decoding("response body is larger than 131072 bytes")) {
            _ = try await probe.send(.get(EIAFuelPriceProvider.url(for: .regular), from: Self.unhurried))
        }
        let transport = RecordingTransport(body: oversized)
        let http = SourceHTTP(transport: transport, clock: clock, userAgent: .current, jitter: { 1 })
        let lines = EIALogLines()
        let provider = EIAFuelPriceProvider(http: http, cache: InMemoryBlobCache(clock: clock), clock: clock, descriptor: Self.unhurried,
                                            report: { lines.append($0) })
        let refused = await provider.prices(for: .regular)
        clock.advance(by: .seconds(60))                                       // an unusable answer, not "no answer": no try after a minute
        let atAMinute = await provider.prices(for: .regular)
        clock.advance(by: .seconds(6 * 3600 - 61))
        let inside = await provider.prices(for: .regular)
        #expect(refused.isEmpty && atAMinute.isEmpty && inside.isEmpty && transport.requests.count == 1)
        clock.advance(by: .seconds(1))                                        // 6 hours on: one more try, refused again
        let after = await provider.prices(for: .regular)
        #expect(after.isEmpty && transport.requests.count == 2)
        #expect(lines.all.count == 2 && lines.all.allSatisfy { $0.hasPrefix("EIA gas_diesel_rss.xml: ") })   // one per refusal, by file
        #expect(transport.requests.allSatisfy { $0.timeoutInterval == Self.unhurried.timeout.timeInterval })   // five minutes each
    }

    @Test func anAreaTheNewFileLacksKeepsItsLastFigureAndWeek() async throws {
        let r = Rig(at: Self.tuesday)
        r.http.on(urlContaining: EIAFixture.rss, reply: .ok(try EIAFixture.data(EIAFixture.rss)), .ok(try EIAFixture.data("rss-next-week.xml")))
        _ = await r.provider.prices(for: .regular)
        r.clock.set(w4ISODate("2026-12-22T16:00:00Z"))
        let p = await r.provider.prices(for: .regular)
        let nextWeek = w4ISODate("2026-12-21T00:00:00Z")
        #expect(p.first(where: { $0.area == .us })
                == FuelPrice(area: .us, grade: .regular, priceMilli: 3350, week: nextWeek, published: w4ISODate("2026-12-22T00:00:00Z")))
        #expect(p.first(where: { $0.area == .padd4 })
                == FuelPrice(area: .padd4, grade: .regular, priceMilli: 3098, week: EIAFixture.week, published: EIAFixture.published))
        #expect(p.count == 19)
        _ = await r.provider.prices(for: .regular)
        #expect(r.http.requests.count == 2)
    }

    @Test func eachGradeAsksOnlyItsOwnFileAndNeverTakesAnotherGrade() async throws {
        let r = Rig(at: Self.tuesday)
        let premiumFile = try EIAFixture.data(EIAFixture.premiumTable)
        r.http.on(urlContaining: "_epmm_", reply: .ok(premiumFile))     // the premium table served at the midgrade address
        r.http.on(urlContaining: "_epmp_", reply: .ok(premiumFile))
        #expect(await r.provider.prices(for: .midgrade).isEmpty)
        let premium = await r.provider.prices(for: .premium)
        #expect(EIAFixture.table(premium, .premium) == EIAFixture.premium && premium.allSatisfy { $0.grade == .premium })
        #expect(await r.provider.prices(for: .midgrade).isEmpty)
        #expect(r.http.requests.map(\.url) == [EIAFuelPriceProvider.url(for: .midgrade), EIAFuelPriceProvider.url(for: .premium)])
    }

    @Test(.timeLimit(.minutes(5))) func requestsCarryOnlyTheAppNameAndVersion() async throws {
        let transport = RecordingTransport(body: try EIAFixture.data(EIAFixture.rss))
        let clock = ManualSourceClock(now: Self.tuesday)
        let http = SourceHTTP(transport: transport, clock: clock, userAgent: .current, jitter: { 1 })
        let provider = EIAFuelPriceProvider(http: http, cache: InMemoryBlobCache(clock: clock), clock: clock, descriptor: Self.unhurried)
        let p = await provider.prices(for: .regular)                          // five minutes to answer (`unhurried`)
        #expect(p.count == 19)
        let request = try #require(transport.requests.first)
        #expect(transport.requests.count == 1)
        #expect(request.timeoutInterval == Self.unhurried.timeout.timeInterval)
        #expect(request.httpMethod == "GET" && request.url?.query == nil)
        #expect(request.allHTTPHeaderFields == ["User-Agent": "Iter/\(UserAgent.current.version)"])
        #expect(UserAgent.configuredContact.isEmpty)
        #expect(request.value(forHTTPHeaderField: "User-Agent")?.contains("@") == false)
    }
}

/// The lines a provider would log, kept for a test.
final class EIALogLines: Sendable {
    private let lines = Mutex<[String]>([])

    var all: [String] { lines.withLock { $0 } }

    func append(_ line: String) { lines.withLock { $0.append(line) } }
}

/// An `HTTPClient` between a provider and a `StubHTTPClient`: it holds each request until `release()`, then lets the stub answer
/// it. A request whose task is cancelled, while held or before, goes on to the stub at once (where a route can answer it as
/// cancelled), and after `release()` nothing is held, so no request through it can hang a test. A test waits for the state it needs
/// with `untilHeld` and `untilArrived`, never for a clock: each returns once that state has come, or at once when the test is
/// cancelled (its time limit passed). A test awaits its callers with `result(of:)`, which releases everything held if the test is
/// cancelled, so every caller ends.
final class EIARequestGate: HTTPClient {
    /// The caller a request is asked for, as a test names it. A provider's attempt asks from a task of its own, which takes the
    /// name of the caller that started it.
    @TaskLocal static var caller: String = "unnamed"

    private struct State {
        var released = false
        var held: [UUID: CheckedContinuation<Void, Never>] = [:]
        var cancelledHolds: Set<UUID> = []
        var callers: [String] = []
        var arrived = 0
        var watchers: [UUID: Watcher] = [:]
        var cancelledWatchers: Set<UUID> = []
    }

    /// A test waiting for `ready(held, arrived)`: the requests held now, and the callers marked as at the provider in all.
    private struct Watcher {
        let ready: @Sendable (_ held: Int, _ arrived: Int) -> Bool
        let continuation: CheckedContinuation<Void, Never>
    }

    private let stub: StubHTTPClient
    private let state = Mutex(State())

    init(answeringFrom stub: StubHTTPClient) { self.stub = stub }

    /// The caller each request was asked for, in the order the requests came.
    var callers: [String] { state.withLock { $0.callers } }

    func send(_ request: SourceRequest) async throws -> SourceResponse {
        let id = UUID()
        let caller = Self.caller
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                let (goesOn, woken): (Bool, [CheckedContinuation<Void, Never>]) = state.withLock { s in
                    s.callers.append(caller)
                    if s.released || s.cancelledHolds.contains(id) { return (true, []) }
                    s.held[id] = continuation
                    return (false, Self.readyWatchers(&s))
                }
                for watcher in woken { watcher.resume() }
                if goesOn { continuation.resume() }
            }
        } onCancel: {
            let found: CheckedContinuation<Void, Never>? = state.withLock { s in
                s.cancelledHolds.insert(id)
                return s.held.removeValue(forKey: id)
            }
            found?.resume()
        }
        return try await stub.send(request)
    }

    /// Lets every held request go on to the stub, and every later one straight through.
    func release() {
        let found: [CheckedContinuation<Void, Never>] = state.withLock { s in
            s.released = true
            let all = Array(s.held.values)
            s.held = [:]
            return all
        }
        for continuation in found { continuation.resume() }
    }

    /// A caller's answer. If the test is cancelled while it waits (its time limit passed), everything held is released, so the
    /// caller ends and the test goes on to fail on what it reads rather than hang.
    func result<T: Sendable>(of task: Task<T, Never>) async -> T {
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            release()
        }
    }

    /// Marks a caller as at the provider and asks the provider for `grade`, both on the provider's own executor. The ask is a call
    /// to the actor this already runs on, so it goes on in place, and the provider looks for a read of the file already running
    /// before its first suspension: nothing else runs on the provider between the mark and that look, so an answer released once
    /// `untilArrived` has returned cannot end that read before this caller has joined it. Were the ask ever to suspend there, a
    /// test would see a second request and fail; it could not pass falsely.
    func arriveAndAsk(_ provider: isolated EIAFuelPriceProvider, for grade: FuelPriceGrade) async -> [FuelPrice] {
        let woken: [CheckedContinuation<Void, Never>] = state.withLock { s in
            s.arrived += 1
            return Self.readyWatchers(&s)
        }
        for watcher in woken { watcher.resume() }
        return await provider.prices(for: grade)
    }

    /// Returns once `count` requests are held at the same moment, however long the provider takes to ask. Returns at once if the
    /// test is cancelled.
    func untilHeld(_ count: Int = 1) async {
        await until { held, _ in held >= count }
    }

    /// Returns once `count` callers have been marked as at the provider (`arriveAndAsk`). Returns at once if the test is cancelled.
    func untilArrived(_ count: Int = 1) async {
        await until { _, arrived in arrived >= count }
    }

    private func until(_ ready: @escaping @Sendable (_ held: Int, _ arrived: Int) -> Bool) async {
        let id = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                let now: Bool = state.withLock { s in
                    if s.cancelledWatchers.contains(id) || ready(s.held.count, s.arrived) { return true }
                    s.watchers[id] = Watcher(ready: ready, continuation: continuation)
                    return false
                }
                if now { continuation.resume() }
            }
        } onCancel: {
            let found: CheckedContinuation<Void, Never>? = state.withLock { s in
                s.cancelledWatchers.insert(id)
                return s.watchers.removeValue(forKey: id)?.continuation
            }
            found?.resume()
        }
    }

    /// With the lock held: takes out every watcher whose state has come, to be resumed once the lock is let go. A request held or
    /// a caller marked is the only change that can make one ready (a cancel or a release only lowers the held count).
    private static func readyWatchers(_ s: inout State) -> [CheckedContinuation<Void, Never>] {
        let held = s.held.count, arrived = s.arrived
        let ready = s.watchers.filter { $0.value.ready(held, arrived) }
        for id in ready.keys { s.watchers[id] = nil }
        return ready.values.map(\.continuation)
    }
}

/// Answers every request with one body and keeps each request as sent.
private final class RecordingTransport: HTTPTransport {
    private let body: Data
    private let log = Mutex<[URLRequest]>([])

    init(body: Data) { self.body = body }

    var requests: [URLRequest] { log.withLock { $0 } }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        log.withLock { $0.append(request) }
        return (body, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: [:])!)
    }
}
