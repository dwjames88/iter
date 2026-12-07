import Foundation
import Testing
import IterAstro
import IterConditions
import IterModel
import IterPlan
import IterSky
import IterStore
@testable import IterFeatures

// E24 (a): when direct light is really on a stop (DESIGN 6.4, O27). The plan's times keep the sun's window; only the words that say when
// the light ends use the terrain-adjusted end, and a terrain line names which side lost light and how many minutes.

private let denver = TimeZone(identifier: "America/Denver")!
/// Mon 7 Dec 2026, 6:20 PM in Moab: the wireframes' clock.
private let terrainNow = ISO8601DateFormatter().date(from: "2026-12-08T01:20:00Z")!

/// A clock time on Thu 10 Dec 2026 in Moab, to the tenth of a second.
private func thu(_ h: Int, _ m: Int, _ s: Double = 0) -> Date {
    LocalDay(year: 2026, month: 12, day: 10).start(in: denver).addingTimeInterval(TimeInterval(h * 3600 + m * 60) + s)
}

private func hm(_ date: Date?) -> String {
    guard let date else { return "nil" }
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = denver
    f.dateFormat = "HH:mm"
    return f.string(from: date)
}

/// A light stop row with the given window and terrain values: the value logic needs nothing else.
private func row(session: LightWindowKind, start: Date?, end: Date?, effective: TimeSpan? = nil, lost: TimeInterval? = nil) -> BuildStop {
    BuildStop(id: UUID(), placeID: UUID(), number: 1, name: "Mesa Arch", locality: "", coordinate: Coordinate(latitude: 38.4, longitude: -109.9),
              kind: .light, session: session, timeZone: denver, time: nil, timeLabel: .setUp, parkAt: nil, walkInMinutes: 10, setUpBufferMinutes: 20,
              dwellMinutes: 0, shootUntil: nil, fixedArrival: nil, options: [], score: nil, scoreIsImproving: false, note: "", issues: [],
              windowStart: start, windowEnd: end, effectiveWindow: effective, terrainLostSeconds: lost)
}

@MainActor
@Suite("Terrain values") struct BuildTerrainTests {
    // MARK: The three states, kept distinct

    @Test func unknownIsNilAndNeverZero() {
        let none = row(session: .goldenMorning, start: thu(7, 25, 47), end: thu(8, 7, 6))
        #expect(none.effectiveWindow == nil && none.terrainLostSeconds == nil && none.terrainNote == nil)
        // With nothing known the words use the sun's own end: the stop row shows the window's end and no terrain line.
        #expect(none.lightEndsAt == thu(8, 7, 6))
    }

    @Test func aSkylineThatTakesNothingIsTheFullWindowAndZero() {
        let full = TimeSpan(start: thu(7, 25, 47), end: thu(8, 7, 6))
        let r = row(session: .goldenMorning, start: full.start, end: full.end, effective: full, lost: 0)
        #expect(r.effectiveWindow == full && r.terrainLostSeconds == 0 && r.terrainNote == nil)
        #expect(r.lightEndsAt == full.end)
    }

    // MARK: Which side, and the minutes as the clock shows them

    @Test func aMorningRidgeDelaysTheStart_ThursdaysMesaArch() throws {
        // Sunrise window 7:25:47 to 8:07:06; direct light from 7:34:01 (SAMPLE-DATA section 4: 493 s after sunrise).
        let r = row(session: .goldenMorning, start: thu(7, 25, 47), end: thu(8, 7, 6), effective: TimeSpan(start: thu(7, 34, 1), end: thu(8, 7, 6)), lost: 493.4)
        let note = try #require(r.terrainNote)
        #expect(note.side == .start && note.seconds == 493.4)
        // 7:25 to 7:34 on the clock is 9 min. The duration rounded would say 8; the two times shown would not agree with it.
        #expect(note.minutes == 9)
        #expect(Int((493.4 / 60).rounded()) == 8)
        #expect(r.lightEndsAt == thu(8, 7, 6), "the end of the light is the sun's: a ridge delays the start")
    }

    @Test func tuesdaysMesaArchReadsTheSameUnderBothRules() throws {
        // SAMPLE-DATA section 2: sunrise 7:24:09, the sun clears the ridge at 7:32:15 (485 s): "8 min after sunrise" (7:24 to 7:32 as displayed).
        let r = row(session: .goldenMorning, start: thu(7, 24, 9), end: thu(8, 5, 21), effective: TimeSpan(start: thu(7, 32, 15), end: thu(8, 5, 21)), lost: 485.45)
        #expect(r.terrainNote?.minutes == 8 && r.terrainNote?.side == .start && Int((485.45 / 60).rounded()) == 8)
    }

    @Test func anEveningRidgeCutsTheEnd_ThursdaysDelicateArch() throws {
        // Golden hour 4:14:44 to 4:56:21; direct light until 4:46:21 (600 s before sunset).
        let r = row(session: .goldenEvening, start: thu(16, 14, 44), end: thu(16, 56, 21), effective: TimeSpan(start: thu(16, 14, 44), end: thu(16, 46, 21)), lost: 600)
        let note = try #require(r.terrainNote)
        #expect(note.side == .end && note.minutes == 10 && note.seconds == 600)
        #expect(hm(r.lightEndsAt) == "16:46")
        #expect(r.windowEnd == thu(16, 56, 21), "the sun's window is untouched")
    }

    @Test func theMinutesAreTheDifferenceOfTheTimesShownForEveryOffsetAndLoss() throws {
        // Every second of the minute the window starts or ends in, and a range of losses: the minutes agree with the clock times shown,
        // are at least 1 whenever there is a line, and are within a minute of the true duration.
        for offset in stride(from: 0.0, to: 60, by: 7.5) {
            for lost in stride(from: 30.0, through: 1_500, by: 41.3) {
                let start = thu(7, 25, offset), end = thu(8, 7, offset)
                let morning = row(session: .goldenMorning, start: start, end: end, effective: TimeSpan(start: start.addingTimeInterval(lost), end: end), lost: lost)
                let evening = row(session: .goldenEvening, start: start, end: end, effective: TimeSpan(start: start, end: end.addingTimeInterval(-lost)), lost: lost)
                for (r, side) in [(morning, BuildTerrainSide.start), (evening, .end)] {
                    guard let note = r.terrainNote else {
                        // No line only when the displayed minute does not move.
                        let a = side == .start ? start : r.effectiveWindow!.end, b = side == .start ? r.effectiveWindow!.start : end
                        #expect(BuildClock.minute(a) == BuildClock.minute(b), "lost \(lost) at +\(offset)s has no line but the clock moves")
                        continue
                    }
                    #expect(note.side == side && note.minutes >= 1 && abs(Double(note.minutes) * 60 - lost) < 60, "lost \(lost) at +\(offset)s: \(note.minutes) min")
                    if side == .start {
                        // Start of the window shown plus the minutes is the time the light really starts, as shown.
                        #expect(BuildClock.minute(start) + note.minutes == BuildClock.minute(r.effectiveWindow!.start))
                    } else {
                        #expect(BuildClock.minute(r.effectiveWindow!.end) + note.minutes == BuildClock.minute(end))
                    }
                }
            }
        }
    }

    @Test func aChangeInsideOneDisplayedMinuteHasNoLineButKeepsItsValues() {
        // 40 s lost, from 4:56:50 to 4:56:10: both times read 4:56, so a line would say 0 min.
        let r = row(session: .goldenEvening, start: thu(16, 14, 44), end: thu(16, 56, 50), effective: TimeSpan(start: thu(16, 14, 44), end: thu(16, 56, 10)), lost: 40)
        #expect(r.terrainNote == nil)
        #expect(r.terrainLostSeconds == 40 && r.effectiveWindow?.end == thu(16, 56, 10))
        #expect(hm(r.lightEndsAt) == "16:56" && hm(r.windowEnd) == "16:56", "the words and the window read the same minute")
    }

    @Test func aSkylineThatHidesTheWholeWindowIsAZeroLengthSpan() throws {
        let start = thu(16, 14, 44), end = thu(16, 56, 21)
        let evening = row(session: .goldenEvening, start: start, end: end, effective: TimeSpan(start: start, end: start), lost: end.timeIntervalSince(start))
        let note = try #require(evening.terrainNote)
        #expect(note.side == .end && note.minutes == 42 && hm(evening.lightEndsAt) == "16:14")
        let morning = row(session: .goldenMorning, start: thu(7, 25, 47), end: thu(8, 7, 6), effective: TimeSpan(start: thu(8, 7, 6), end: thu(8, 7, 6)), lost: 2479)
        #expect(morning.terrainNote?.side == .start && morning.terrainNote?.minutes == 42)
    }

    // MARK: From a stop's conditions report

    /// The harness trip (Canyon Country, from 2026-10-06) with a fake Conditions source.
    private func harness() throws -> (BuildHarness, BuildModel) {
        let h = try BuildHarness()
        return (h, h.model())
    }

    private func slot(_ h: BuildHarness, _ model: BuildModel, _ name: String, day: Int) -> FakeConditions.Key {
        FakeConditions.Key(placeID: model.stop(named: name)!.placeID, day: h.day.adding(days: day))
    }

    @Test func noReportAndNoHorizonAreUnknownAKnownHorizonIsNot() throws {
        let (h, model) = try harness()
        let mesa = try #require(model.stop(named: "Mesa Arch"))
        let window = TimeSpan(start: try #require(mesa.windowStart), end: try #require(mesa.windowEnd))
        // 1. No report yet.
        #expect(mesa.effectiveWindow == nil && mesa.terrainLostSeconds == nil)
        // 2. A report with no terrain horizon (still loading, or none available): unknown, however complete the scores are.
        h.conditions.samples[slot(h, model, "Mesa Arch", day: 2)] = ConditionsSample(tier: .complete, scores: [mesa.session: 80])
        model.refreshIfChanged()
        #expect(model.stop(named: "Mesa Arch")?.effectiveWindow == nil && model.stop(named: "Mesa Arch")?.terrainLostSeconds == nil)
        #expect(model.stop(named: "Mesa Arch")?.score == 80)
        // 3. A known horizon that takes nothing: the full window and 0.
        h.conditions.samples[slot(h, model, "Mesa Arch", day: 2)] = ConditionsSample(
            tier: .complete, scores: [mesa.session: 80], terrain: [mesa.session: ConditionsTerrain(span: window, effectiveSpan: window, lostSeconds: 0)])
        model.refreshIfChanged()
        var now = try #require(model.stop(named: "Mesa Arch"))
        #expect(now.effectiveWindow == window && now.terrainLostSeconds == 0 && now.terrainNote == nil)
        // 4. A known horizon that takes light.
        let cut = TimeSpan(start: window.start.addingTimeInterval(600), end: window.end)
        h.conditions.samples[slot(h, model, "Mesa Arch", day: 2)] = ConditionsSample(
            tier: .complete, scores: [mesa.session: 80], terrain: [mesa.session: ConditionsTerrain(span: window, effectiveSpan: cut, lostSeconds: 600)])
        model.refreshIfChanged()
        now = try #require(model.stop(named: "Mesa Arch"))
        #expect(now.effectiveWindow == cut && now.terrainLostSeconds == 600 && now.terrainNote?.side == .start)
        // The plan's times keep the sun's window.
        #expect(now.windowStart == mesa.windowStart && now.windowEnd == mesa.windowEnd && now.setUpBy == mesa.setUpBy && now.time == mesa.time && now.parkAt == mesa.parkAt)
    }

    @Test func thePlansTimesDoNotMoveWhenTheTerrainDoes() throws {
        let (h, model) = try harness()
        let before = model.rows
        for (name, day) in [("Mesa Arch", 2), ("Delicate Arch", 2), ("Horseshoe Bend", 0)] {
            let stop = try #require(model.stop(named: name))
            let window = TimeSpan(start: try #require(stop.windowStart), end: try #require(stop.windowEnd))
            let cut = stop.session == .goldenMorning ? TimeSpan(start: window.start.addingTimeInterval(500), end: window.end) : TimeSpan(start: window.start, end: window.end.addingTimeInterval(-700))
            h.conditions.samples[slot(h, model, name, day: day)] = ConditionsSample(
                tier: .complete, terrain: [stop.session: ConditionsTerrain(span: window, effectiveSpan: cut, lostSeconds: 500)])
        }
        model.refreshIfChanged()
        // Every drive row (leave-by, margin, spare) and every stop's window, set-up and park time are what they were.
        #expect(model.driveRows == before.compactMap(\.drive))
        for stop in model.stopRows {
            let old = before.compactMap { if case .stop(let s) = $0.kind { s } else { nil } }.first { $0.id == stop.id }!
            #expect(stop.windowStart == old.windowStart && stop.windowEnd == old.windowEnd && stop.setUpBy == old.setUpBy)
            #expect(stop.time == old.time && stop.parkAt == old.parkAt && stop.shootUntil == old.shootUntil && stop.options == old.options)
        }
        #expect(model.stop(named: "Mesa Arch")?.terrainLostSeconds == 500 && model.stop(named: "Delicate Arch")?.terrainNote?.side == .end)
    }

    @Test func aLodgingAndAWaypointHaveNoWindowSoNoTerrain() throws {
        let (h, model) = try harness()
        for stop in model.stopRows where stop.kind != .light {
            let span = TimeSpan(start: thu(7, 0), end: thu(8, 0))
            h.conditions.samples[slot(h, model, stop.name, day: stop.dayIndexForTest(in: model))] = ConditionsSample(
                tier: .complete, terrain: Dictionary(uniqueKeysWithValues: LightWindowKind.allCases.map { ($0, ConditionsTerrain(span: span, effectiveSpan: span, lostSeconds: 0)) }))
        }
        model.refreshIfChanged()
        for stop in model.stopRows where stop.kind != .light { #expect(stop.effectiveWindow == nil && stop.terrainLostSeconds == nil, "\(stop.name)") }
    }

    @Test func aBetterTierNeverLosesTheTerrainItHad() throws {
        let (h, model) = try harness()
        let stop = try #require(model.stop(named: "Delicate Arch"))
        let window = TimeSpan(start: try #require(stop.windowStart), end: try #require(stop.windowEnd))
        let cut = TimeSpan(start: window.start, end: window.end.addingTimeInterval(-600))
        let key = slot(h, model, "Delicate Arch", day: 2)
        h.conditions.samples[key] = ConditionsSample(tier: .nearTerm, terrain: [stop.session: ConditionsTerrain(span: window, effectiveSpan: cut, lostSeconds: 600)])
        model.refreshIfChanged()
        #expect(model.stop(named: "Delicate Arch")?.terrainLostSeconds == 600)
        // An incomplete report that does not carry the terrain yet keeps what is on screen; a lower tier replaces nothing.
        h.conditions.samples[key] = ConditionsSample(tier: .nearTerm, scores: [stop.session: 60], pendingSources: [.noaaNOMADS])
        model.refreshIfChanged()
        #expect(model.stop(named: "Delicate Arch")?.terrainLostSeconds == 600 && model.stop(named: "Delicate Arch")?.score == 60)
        h.conditions.samples[key] = ConditionsSample(tier: .quick, terrain: [:])
        model.refreshIfChanged()
        #expect(model.stop(named: "Delicate Arch")?.terrainLostSeconds == 600)
        // The complete report is the truth, whatever it says.
        h.conditions.samples[key] = ConditionsSample(tier: .complete, terrain: [stop.session: ConditionsTerrain(span: window, effectiveSpan: window, lostSeconds: 0)])
        model.refreshIfChanged()
        #expect(model.stop(named: "Delicate Arch")?.terrainLostSeconds == 0 && model.stop(named: "Delicate Arch")?.effectiveWindow == window)
    }

    @Test func aTerrainChangeAloneRepublishesTheRows() throws {
        let (h, model) = try harness()
        let stop = try #require(model.stop(named: "Delicate Arch"))
        let window = TimeSpan(start: try #require(stop.windowStart), end: try #require(stop.windowEnd))
        let key = slot(h, model, "Delicate Arch", day: 2)
        h.conditions.samples[key] = ConditionsSample(tier: .complete, scores: [stop.session: 70])
        model.refreshIfChanged()
        let rebuilds = model.recomputeCount
        // Same tier, same scores; the horizon arrives.
        h.conditions.samples[key] = ConditionsSample(tier: .complete, scores: [stop.session: 70],
                                                     terrain: [stop.session: ConditionsTerrain(span: window, effectiveSpan: window, lostSeconds: 0)])
        model.refreshIfChanged()
        #expect(model.recomputeCount == rebuilds + 1 && model.stop(named: "Delicate Arch")?.terrainLostSeconds == 0)
    }

    // MARK: From a report: the place card's own values

    @Test func aReportWithAHorizonGivesEveryWindowAnEntryAndOneWithoutGivesNone() throws {
        let day = ConditionsFixtures.today
        // The fixture's ridge (azimuth 80 to 110, 9 degrees) delays the sunrise window; the evening is clear of it.
        let withHorizon = ConditionsFixtures.report(day: day)
        let terrain = ConditionsTerrain.windows(of: withHorizon)
        #expect(Set(terrain.keys) == Set(withHorizon.daylight.windows.map(\.kind)))
        let morning = try #require(terrain[.goldenMorning])
        #expect(morning.lostSeconds > 0 && morning.effectiveSpan.start > morning.span.start && morning.effectiveSpan.end == morning.span.end)
        #expect(abs(morning.lostSeconds - (morning.span.duration - morning.effectiveSpan.duration)) < 1)
        // The 2.5 degree skyline also takes a little off the evening golden hour.
        let evening = try #require(terrain[.goldenEvening])
        #expect(evening.lostSeconds > 0 && evening.effectiveSpan.start == evening.span.start && evening.effectiveSpan.end < evening.span.end)
        // The engine does not cut blue hour or night: with a known horizon they are the full window and 0, never nil.
        for kind in [LightWindowKind.blueEvening, .night] {
            let t = try #require(terrain[kind], "\(kind)")
            #expect(t.lostSeconds == 0 && t.effectiveSpan == t.span, "a known horizon that takes nothing is the full window and 0 (\(kind))")
        }
        // No horizon in the report: unknown, never zero.
        var none = ConditionsFixtures.Options()
        none.withHorizon = false
        #expect(ConditionsTerrain.windows(of: ConditionsFixtures.report(day: day, options: none)).isEmpty)
    }

    @Test func theBuildersTerrainIsThePlaceCardsForEveryWindow() throws {
        // Same report, same derivation: `WindowDetail.effectiveSpan` and `terrainLostSeconds` are what the card shows.
        for tier in [ForecastTier.complete, .nearTerm] {
            var options = ConditionsFixtures.Options()
            options.tier = tier
            let report = ConditionsFixtures.report(day: ConditionsFixtures.today, options: options)
            let terrain = ConditionsTerrain.windows(of: report)
            let card = ConditionsDerivation.windows(report)
            let known = ConditionsDerivation.horizon(report).load == .known
            #expect(terrain.isEmpty == !known, "\(tier)")
            for window in card where known {
                let t = try #require(terrain[window.kind], "\(tier) \(window.kind)")
                #expect(t.effectiveSpan == (window.effectiveSpan ?? window.span) && t.lostSeconds == (window.terrainLostSeconds ?? 0) && t.span == window.span)
            }
        }
    }
}

// MARK: - The sample trip, with the real conditions reports

/// The sample trip ("Canyon Country") at the wireframes' clock, its model opened so the Conditions store loads every stop's report for its
/// day, and waited for until every light stop has its terrain.
@MainActor
private struct LoadedSample {
    let container: AppContainer
    let trip: Trip
    let model: BuildModel
    /// The rows before any report arrived: no terrain, the same plan.
    let before: [BuildRow]

    init() async throws {
        var options = LaunchOptions()
        options.fixedLocation = Coordinate(latitude: 38.5733, longitude: -109.5498)
        options.seedTrip = true
        container = try AppContainer.sample(options: options, now: { terrainNow }, seed: true)
        trip = try #require(container.library.trips.values().first { $0.name == SampleLibrary.tripName })
        model = container.makeBuildModel(tripID: trip.id)
        before = model.rows
        model.open()
        let loaded = await settle { model.refreshIfChanged(); return model.stopRows.filter { $0.kind == .light }.allSatisfy { $0.terrainLostSeconds != nil } }
        #expect(loaded, "the sample's reports did not arrive")
    }

    func stop(_ name: String) -> BuildStop { model.stop(named: name)! }
}

@MainActor
@Suite("Terrain values on the sample trip") struct BuildSampleTerrainTests {
    @Test func thursdaysMesaArchAndDelicateArchAreSampleDataSectionFour() async throws {
        let s = try await LoadedSample()
        defer { s.model.close() }
        // Mesa Arch, sunrise window 7:25:47 to 8:07:06: direct light from 7:34:01 (SAMPLE-DATA: 493 s after sunrise).
        let mesa = s.stop("Mesa Arch")
        let m = try #require(mesa.effectiveWindow)
        #expect(hm(mesa.windowStart) == "07:25" && hm(mesa.windowEnd) == "08:07")
        #expect(hm(m.start) == "07:34" && m.end == mesa.windowEnd)
        // SAMPLE-DATA's 493 s is the duration; the engine's is 7:34:01.x less 7:25:47.x.
        #expect(abs(try #require(mesa.terrainLostSeconds) - 493.5) < 1.5)
        let mn = try #require(mesa.terrainNote)
        #expect(mn.side == .start && mn.minutes == 9 && abs(mn.seconds - 493.5) < 1.5)
        #expect(hm(mesa.lightEndsAt) == "08:07", "'Sunrise · until 8:07 AM'")
        // Delicate Arch, golden hour 4:14:44 to 4:56:21: direct light until 4:46:21 (600 s before sunset).
        let delicate = s.stop("Delicate Arch")
        let d = try #require(delicate.effectiveWindow)
        #expect(hm(delicate.windowStart) == "16:14" && hm(delicate.windowEnd) == "16:56")
        #expect(d.start == delicate.windowStart && hm(d.end) == "16:46")
        #expect(abs(try #require(delicate.terrainLostSeconds) - 600) < 1.5)
        let dn = try #require(delicate.terrainNote)
        #expect(dn.side == .end && dn.minutes == 10)
        #expect(hm(delicate.lightEndsAt) == "16:46", "'Golden hour · until 4:46 PM'")
    }

    @Test func theEffectiveWindowIsInsideTheSunsWindowAndThePlansTimesAreUnchanged() async throws {
        let s = try await LoadedSample()
        defer { s.model.close() }
        for stop in s.model.stopRows where stop.kind == .light {
            let window = TimeSpan(start: try #require(stop.windowStart), end: try #require(stop.windowEnd))
            let effective = try #require(stop.effectiveWindow, "\(stop.name)")
            #expect(effective.start >= window.start && effective.end <= window.end && effective.start <= effective.end, "\(stop.name)")
            #expect(abs((window.duration - effective.duration) - (stop.terrainLostSeconds ?? -1)) < 1e-6, "\(stop.name)")
        }
        // Lodging and waypoint: no window, no terrain, whatever the report says.
        for name in ["Lodging in Page", "Lodging in Moab", "Fuel in Hanksville"] {
            #expect(s.stop(name).effectiveWindow == nil && s.stop(name).terrainLostSeconds == nil && s.stop(name).terrainNote == nil, "\(name)")
        }
        // The plan, drive by drive, is what the scheduler had before: leave-bys and margins carry no terrain.
        let beforeStops = s.before.compactMap { if case .stop(let stop) = $0.kind { stop } else { nil } }
        let beforeDrives = s.before.compactMap(\.drive)
        #expect(beforeStops.allSatisfy { $0.effectiveWindow == nil && $0.terrainLostSeconds == nil }, "before any report the terrain is unknown")
        #expect(s.model.driveRows.map(\.leaveBy) == beforeDrives.map(\.leaveBy) && s.model.driveRows.map(\.marginSeconds) == beforeDrives.map(\.marginSeconds))
        #expect(s.model.driveRows.map(\.spareSeconds) == beforeDrives.map(\.spareSeconds) && s.model.driveRows.map(\.parkBy) == beforeDrives.map(\.parkBy))
        #expect(s.model.stopRows.map(\.windowStart) == beforeStops.map(\.windowStart) && s.model.stopRows.map(\.setUpBy) == beforeStops.map(\.setUpBy))
        #expect(s.model.stopRows.map(\.time) == beforeStops.map(\.time) && s.model.stopRows.map(\.windowEnd) == beforeStops.map(\.windowEnd))
    }

    @Test func theSampleTripsTerrainIsThePlaceCardsForTheSamePlaceAndDay() async throws {
        let s = try await LoadedSample()
        defer { s.model.close() }
        for stop in s.trip.stops where stop.kind == .light {
            let card = s.container.makeConditionsModel(place: stop.place, selectedDay: s.trip.day(stop.dayIndex))
            card.start()
            let ready = await settle { card.horizon.load == .known && card.windows.contains { $0.kind == stop.session } }
            #expect(ready, "\(stop.place.name): the place card did not load")
            let window = try #require(card.windows.first { $0.kind == stop.session })
            let row = s.stop(stop.place.name)
            #expect(row.effectiveWindow == (window.effectiveSpan ?? window.span), "\(stop.place.name)")
            #expect(row.terrainLostSeconds == (window.terrainLostSeconds ?? 0), "\(stop.place.name)")
            #expect(row.windowStart == window.span.start && row.windowEnd == window.span.end, "the plan's window is the report's window: \(stop.place.name)")
            card.stop()
        }
    }
}

private extension BuildStop {
    /// The day index of a stop, from the model's own rows.
    @MainActor func dayIndexForTest(in model: BuildModel) -> Int {
        var day = 0
        for row in model.rows {
            if case .dayHeader(let h) = row.kind { day = h.index }
            if case .stop(let s) = row.kind, s.id == id { return day }
        }
        return day
    }
}
