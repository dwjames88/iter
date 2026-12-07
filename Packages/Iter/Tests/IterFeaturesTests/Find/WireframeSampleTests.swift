import Foundation
import Testing
import IterModel
import IterSources
import IterStore
import IterConditions
@testable import IterFeatures

/// The sample at the fixed clock (2026-12-07T18:20:00-07:00, Moab 38.5733,-109.5498) against the figures of
/// docs/redesign/wireframes/SAMPLE-DATA.md: the Home rows, the Suggestions for "arch" and the Results for
/// "viewpoints near Canyonlands". Every figure asserted here is the sheet's; none is copied from a run. The `WF` lines a run prints are
/// the values as the code produces them, for the report.
@MainActor
@Suite("Wireframe sample: Home, Suggestions, Results") struct WireframeSampleTests {
    static let args = ["-IterInMemoryStore", "YES", "-IterSampleDataEnabled", "YES", "-IterSeedTrip", "YES", "-IterLocation", "38.5733,-109.5498",
                       "-IterNow", "2026-12-07T18:20:00-07:00"]
    static let denver = TimeZone(identifier: "America/Denver")!
    static let fast = FindConfiguration(slowAfter: .seconds(6), tick: .seconds(3600), driveTimeCount: 10, driveTimeConcurrency: 2, lookupTimeout: .seconds(2))
    static let clock = Date(timeIntervalSince1970: 1_796_692_800)

    static func container() throws -> AppContainer {
        try AppContainer.live(options: LaunchOptions(arguments: args), bundleID: "com.dwjames.iter.render", environment: [:])
    }

    /// "7:24 AM", with the zone's abbreviation when it is not the device's (the sheet's "3:59 PM PST"). The test device is Denver.
    static func clockText(_ date: Date, in zone: TimeZone) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = zone
        f.dateFormat = "h:mm a"
        let text = f.string(from: date)
        // "Not the device's zone" is judged by the clock it keeps at that instant, not by its name: Phoenix is Mountain Standard Time in
        // December (the sheet's Horseshoe Bend reads "7:26 AM"), and an hour apart from Denver in summer.
        return zone.secondsFromGMT(for: date) == denver.secondsFromGMT(for: date) ? text : text + " " + (zone.abbreviation(for: date) ?? "")
    }

    static func miles(_ meters: Double) -> Int { Int((meters / 1609.344).rounded()) }
    static func km(_ meters: Double) -> Double { (meters / 100).rounded() / 10 }

    /// Waits until each id's slot holds the complete report (a quick one scores a few points differently; the sheet's numbers are complete).
    static func settled(_ c: AppContainer, _ rows: @MainActor () -> [(id: UUID, day: LocalDay?)]) -> Bool {
        let list = rows()
        return !list.isEmpty && list.allSatisfy { row in
            guard let day = row.day, case .ready(let report) = c.conditions.state(for: row.id, day: day) else { return false }
            return report.tier == .complete
        }
    }

    // MARK: Home (sheet section 1; wireframes 02, 03)

    @Test func homeRowsAreTheSheetsFiveSavedPlaces() async throws {
        let c = try Self.container()
        let home = c.makeLibraryModel(timeZone: Self.denver)
        home.setVisiblePlaces(Set(home.homePlaces.map(\.id)))
        #expect(await waitUntil(.seconds(120)) {
            Self.settled(c) { home.homePlaces.map { ($0.id, $0.score?.day) } } && home.homePlaces.allSatisfy { $0.drive?.basis.isRouted == true }
        })
        // name, window, starts, score, drive minutes, km, miles
        let sheet: [(String, LightWindowKind, String, Int, Int, Double, Int)] = [
            ("Mesa Arch", .goldenMorning, "7:24 AM", 58, 38, 44.8, 28),
            ("Delicate Arch", .goldenEvening, "4:14 PM", 31, 22, 25.3, 16),
            ("Goblin Valley", .goldenEvening, "4:20 PM", 46, 112, 130.8, 81),
            ("Horseshoe Bend", .goldenMorning, "7:26 AM", 85, 285, 332.0, 206),
            ("Tunnel View", .goldenEvening, "3:59 PM PST", 58, 992, 1157.4, 719),
        ]
        #expect(home.homePlaces.map(\.name) == sheet.map(\.0), "pinned Mesa Arch, then nearest by drive: 22 min, 1 h 52, 4 h 45, 16 h 32")
        for (row, expected) in zip(home.homePlaces, sheet) {
            let score = try #require(row.score), drive = try #require(row.drive)
            let start = Self.clockText(score.start, in: score.timeZone)
            print("WF HOME \(row.name) | \(score.kind) \(start) \(score.value.map(String.init) ?? "–") | day +\(score.daysFromToday(now: Self.clock)) | \(drive.minutes) min \(Self.km(drive.meters ?? 0)) km \(Self.miles(drive.meters ?? 0)) mi | \(drive.basis) estimate=\(drive.isEstimate)")
            #expect(score.kind == expected.1 && start == expected.2 && score.value == expected.3, "\(row.name) score and time")
            #expect(score.daysFromToday(now: Self.clock) == 1, "each \"tomorrow\", by the clock in the place's own zone")
            #expect(drive.minutes == expected.4 && Self.miles(drive.meters ?? 0) == expected.6 && abs(Self.km(drive.meters ?? 0) - expected.5) < 0.11, "\(row.name) drive")
            #expect(drive.isEstimate, "the sample router's figures are estimates and say so")
        }
        #expect(home.savedPlaces.count == 8, "\"Show All 8\"")
    }

    @Test func homeTripsAndRecentsAreTheSheetsThree() throws {
        let c = try Self.container()
        let home = c.makeLibraryModel(timeZone: Self.denver)
        let byName = Dictionary(uniqueKeysWithValues: home.trips.map { ($0.name, $0) })
        let canyon = try #require(byName["Canyon Country"]), recon = try #require(byName["Moab Recon"]), sierra = try #require(byName["Eastern Sierra Autumn"])
        #expect(home.nextTrip?.id == canyon.id && canyon.isPinned)
        #expect(canyon.startDay == LocalDay(year: 2026, month: 12, day: 8) && canyon.endDay == LocalDay(year: 2026, month: 12, day: 11) && canyon.stopCount == 9)
        #expect(canyon.daysUntilStart(from: home.today) == 1, "\"tomorrow\"")
        #expect(recon.startDay == LocalDay(year: 2026, month: 12, day: 28) && recon.endDay == LocalDay(year: 2026, month: 12, day: 29) && recon.stopCount == 0 && recon.folderID != nil)
        #expect(sierra.startDay == LocalDay(year: 2027, month: 1, day: 22) && sierra.endDay == LocalDay(year: 2027, month: 1, day: 24) && sierra.stopCount == 6)
        #expect(sierra.startDay.year != home.today.year, "\"Jan 22, 2027\" carries its year; the others do not")
        let recents = c.makeRecentSearches()
        #expect(recents.entries.map(\.text) == ["viewpoints near Canyonlands", "Dead Horse Point"])
        print("WF TRIPS \(home.trips.map { "\($0.name) \($0.startDay)..\($0.endDay) \($0.stopCount) stops +\($0.daysUntilStart(from: home.today))d" })")
        print("WF RECENTS \(recents.entries.map { "\($0.text) [\($0.resultCount.map(String.init) ?? "-")] +\($0.daysAgo(now: Self.clock, timeZone: Self.denver))d" })")
    }

    // MARK: Suggestions (sheet section 1, last paragraph; wireframe 04)

    @Test func typingArchGivesTheListOfWireframe04() async throws {
        let c = try Self.container()
        let find = c.makeFindModel(configuration: Self.fast)
        find.text = "arch"
        #expect(find.suggestions.askText == "arch", "row 1: Ask Iter for arch photo spots")
        #expect(find.localMatches.map(\.name) == ["Mesa Arch", "Delicate Arch"], "row 2, Saved, at once")
        #expect(await waitUntil(.seconds(120)) { !find.completions.isEmpty && Self.settled(c) { find.localMatches.map { ($0.place.id, $0.score?.day) } } })
        #expect(find.completions.map(\.title) == ["Mobius Arch, Alabama Hills", "Keyhole Arch, Pfeiffer Beach", "arches"], "row 3, after Mesa Arch and Delicate Arch are dropped")
        #expect(find.completions.map(\.subtitle) == ["Lone Pine, CA", "Big Sur, CA", ""])
        #expect(find.completions.map(\.kind) == [.place, .place, .query])
        #expect(find.completions[0].titleSegments.filter(\.isHighlighted).map(\.text) == ["Arch"] && find.completions[2].titleSegments.first?.isHighlighted == true)
        let saved = find.localMatches
        #expect(saved.map { $0.score?.value } == [58, 31])
        #expect(saved.map { Self.clockText($0.score!.start, in: $0.score!.timeZone) } == ["7:24 AM", "4:14 PM"])
        #expect(saved.allSatisfy { $0.score?.daysFromToday(now: Self.clock) == 1 }, "\"tomorrow\"")
        #expect(saved.map { $0.score!.kind } == [.goldenMorning, .goldenEvening])
        #expect(find.completionNotice == nil && find.suggestions.coordinate == nil)
        print("WF ASK \(find.suggestions.askText ?? "-")")
        for m in saved { print("WF SAVED \(m.name) | \(m.subtitle) | \(m.score!.kind) \(Self.clockText(m.score!.start, in: m.score!.timeZone)) tomorrow=\(m.score!.daysFromToday(now: Self.clock) == 1) | \(m.score!.value!)") }
        for m in find.completions { print("WF COMPLETION \(m.kind) \(m.title) | \(m.subtitle)") }
    }

    // MARK: Results (sheet section 2; wireframe 09)

    @Test func viewpointsNearCanyonlandsGivesTheSheetsTwoRows() async throws {
        let c = try Self.container()
        let find = c.makeFindModel(configuration: Self.fast)
        // The order is set when every score has come in, never by the bounded wait passing while the sample store is still computing.
        find.sortSettleWait = .seconds(3600)
        find.text = "viewpoints near Canyonlands"
        find.submit()
        #expect(await waitUntil(.seconds(120)) {
            find.phase == .finished && find.rows.count == 2 && find.rows.allSatisfy { $0.drive?.basis.isRouted == true } && find.sortPhase == .sorted
                && Self.settled(c) { find.rows.map { row in (find.scoreTargets[row.id]?.place.id ?? UUID(), row.score?.day) } }
        })
        #expect(find.area?.name == "Canyonlands")
        #expect(find.progress.done == 3 && find.progress.total == 3, "\"3 sources\"")
        #expect(find.chips.contains { $0.state == .unavailable }, "Apple Intelligence, Reddit and Google are not set up")
        // The chips read "Sunrise" and "Tomorrow" by default: the next sunrise or sunset window that has not ended at 6:20 PM, for both rows.
        let target = try #require(find.resolvedScoreTarget)
        #expect(find.scoreTarget == .nextLight && target.window == .goldenMorning && target.day == LocalDay(year: 2026, month: 12, day: 8) && target.dayOffset == 1)
        #expect(target.zoneIdentifier == "America/Denver" && !target.zoneIsEstimate)
        #expect(find.sort == .bestLight && find.rows.map(\.name) == ["Mesa Arch", "Dead Horse Point"], "Best Light: 58 before 55, as wireframe 09 lists them")
        #expect(find.rows.allSatisfy { $0.zone?.isEstimate == false })
        let rows = Dictionary(uniqueKeysWithValues: find.rows.map { ($0.name, $0) })
        let mesa = try #require(rows["Mesa Arch"]), dead = try #require(rows["Dead Horse Point"])
        #expect(Set(rows.keys) == ["Mesa Arch", "Dead Horse Point"])
        #expect(mesa.kindsText == "Arch" && dead.kindsText == "Viewpoint")
        #expect(mesa.verification == .singleSource && dead.verification == .singleSource && mesa.sourceNames.count == 1)
        #expect(mesa.isSaved && !dead.isSaved, "Mesa Arch is in the sample library: \"Single source · Saved\"")
        let m = try #require(mesa.drive), d = try #require(dead.drive)
        #expect(m.minutes == 38 && Self.miles(m.meters!) == 28 && abs(Self.km(m.meters!) - 44.8) < 0.11)
        #expect(d.minutes == 22 && Self.miles(d.meters!) == 16 && abs(Self.km(d.meters!) - 26.2) < 0.11)
        let ms = try #require(mesa.score), ds = try #require(dead.score)
        #expect(ms.value == 58 && Self.clockText(ms.start, in: ms.timeZone) == "7:24 AM" && ms.kind == .goldenMorning)
        #expect(ds.value == 55 && Self.clockText(ds.start, in: ds.timeZone) == "7:23 AM" && ds.kind == .goldenMorning)
        #expect(ms.daysFromToday(now: Self.clock) == 1 && ds.daysFromToday(now: Self.clock) == 1)
        #expect(c.makeRecentSearches().entries.first?.resultCount == find.rows.count, "the seeded recent's \"2 places\" is what this search finds")
        #expect(find.recents?.entries.first?.text == "viewpoints near Canyonlands" && find.recents?.entries.first?.resultCount == 2)
        for row in find.rows {
            let drive = row.drive!, score = row.score!
            print("WF RESULT \(row.name) | \(row.kindsText) | \(row.verification) | saved=\(row.isSaved) | \(drive.minutes) min \(Self.km(drive.meters!)) km \(Self.miles(drive.meters!) ) mi | \(Self.clockText(score.start, in: score.timeZone)) \(score.value!) | +\(score.daysFromToday(now: Self.clock))d")
        }
        print("WF RESULT header: \(find.rows.count) places, area \(find.area?.name ?? "-"), \(find.progress.total) sources, order \(find.rows.map(\.name))")
    }

    // MARK: DESIGN.md 2.2, acceptance 2

    /// The spec says typing "mesa" with the sample completer shows "**Mesa** Arch Trailhead". The catalogue has no such place; it has
    /// "Mesa Arch", which is also a saved place, so the Saved row carries it and the completer's duplicate is dropped.
    @Test func typingMesaShowsMesaArchWithOnlyMesaBoldNotATrailhead() async throws {
        let c = try Self.container()
        let find = c.makeFindModel(configuration: Self.fast)
        find.text = "mesa"
        let saved = try #require(find.localMatches.first)
        #expect(saved.name == "Mesa Arch" && saved.nameHighlights == [0..<4], "only \"Mesa\" is bold")
        #expect(CuratedSpots.all.allSatisfy { !$0.name.localizedCaseInsensitiveContains("Trailhead") }, "the catalogue has no Mesa Arch Trailhead")
        let raw = try #require(c.makeSearchCompleter()).self as? SampleCompleter
        #expect(raw?.completions(for: "mesa", region: nil).map(\.title) == ["Mesa Arch"], "what the sample completer itself returns")
        // The completer's list for "mesa" has reached the model (the signal), and its one row repeats the Saved row, so it was dropped.
        #expect(await waitUntil(.seconds(120)) { find.completionListsReceived >= 1 })
        #expect(find.completions.isEmpty, "that completion repeats the Saved row, so it is dropped")
    }
}

