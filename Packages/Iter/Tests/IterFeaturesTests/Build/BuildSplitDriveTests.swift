import Foundation
import Testing
import IterCosts
import IterModel
import IterPlan
import IterSources
import IterStore
@testable import IterFeatures

// DESIGN 6.1 "A stop added into a drive" (R16-5, R17-3, R18-1, R19-2, R19-3; COORDINATION A47 (2), A49, A54): until both of its own drives
// answer, a stop dropped between two stops whose drive Iter holds in memory is timed from that drive split where the stop lies
// (`Leg.estimates(splitting:at:)`), so the day does not under-read. The fixture is Montana's Sunday: Libby to Sandpoint is the fixture's
// fourth drive, 169,464 m and 7,260 s, routed; "Trestle Creek Café" is an invented place off it. The trip-costs lane's find-stops
// confirmation (tc9a) is signed and not built, so "equals the confirmation to the second" is NOT tested here; the timeline is compared
// with the schedule of the two halves made in the test.

/// Invented: 8 km north of the straight line from Libby to Sandpoint, a little past its middle.
private let cafeCoordinate = Coordinate(latitude: 48.40, longitude: -116.10)
private let cafeName = "Trestle Creek Café"

// MARK: A router that only estimates

/// Answers every pair with `Leg.estimate(from:to:)`, the house's straight-line estimate (1.3 x the straight line at 70 km/h), as `SampleRouting`
/// did for every pair before the Montana fixture's five drives were given their routed legs. Stamped as an estimate in the route.
private struct EstimateOnlyRouting: RoutingProvider {
    let descriptor = SourceCatalogue.appleDirections

    func route(from: Coordinate, to: Coordinate, departing: Date?) async throws -> Route {
        Route(leg: .estimate(from: from, to: to), departing: departing)
    }

    func eta(from: Coordinate, to: Coordinate, departing: Date) async throws -> ETA {
        let leg = Leg.estimate(from: from, to: to)
        return ETA(seconds: leg.seconds, arrival: departing.addingTimeInterval(leg.seconds), departing: departing)
    }
}

// MARK: A router that waits

/// A router whose calls wait, in the order they came, until the test lets them go, and then answer as `inner` does. Nothing here reads a
/// clock: a test lets calls through with `release` and gives the main actor turns until the model has taken the answer.
final class StepRouting: RoutingProvider, @unchecked Sendable {
    struct Call: Equatable, Sendable { var from: Coordinate; var to: Coordinate }

    let descriptor = SourceCatalogue.appleDirections
    private let inner: any RoutingProvider
    private let lock = NSLock()
    private var recorded: [Call] = []
    private var waiters: [(id: UUID, continuation: CheckedContinuation<Void, any Error>)] = []
    private var credits = 0
    private var everything = false

    init(inner: any RoutingProvider = FakeRouting()) { self.inner = inner }

    /// Every call asked, in order.
    var calls: [Call] { lock.withLock { recorded } }
    /// The calls waiting to be let through.
    var waitingCount: Int { lock.withLock { waiters.count } }

    /// Lets the oldest `count` waiting calls through (calls that come later are let through until the count is spent).
    func release(_ count: Int = 1) {
        let ready = lock.withLock { () -> [CheckedContinuation<Void, any Error>] in
            var out: [CheckedContinuation<Void, any Error>] = []
            for _ in 0..<count {
                if waiters.isEmpty { credits += 1 } else { out.append(waiters.removeFirst().continuation) }
            }
            return out
        }
        for continuation in ready { continuation.resume() }
    }

    func releaseAll() {
        let ready = lock.withLock { () -> [CheckedContinuation<Void, any Error>] in
            everything = true
            defer { waiters = [] }
            return waiters.map(\.continuation)
        }
        for continuation in ready { continuation.resume() }
    }

    func route(from: Coordinate, to: Coordinate, departing: Date?) async throws -> Route {
        lock.withLock { recorded.append(Call(from: from, to: to)) }
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let go = lock.withLock { () -> Bool in
                    if everything { return true }
                    if credits > 0 { credits -= 1; return true }
                    waiters.append((id, continuation))
                    return false
                }
                if go { continuation.resume() }
            }
        } onCancel: {
            let waiting = lock.withLock { () -> CheckedContinuation<Void, any Error>? in
                guard let index = waiters.firstIndex(where: { $0.id == id }) else { return nil }
                return waiters.remove(at: index).continuation
            }
            waiting?.resume(throwing: CancellationError())
        }
        return try await inner.route(from: from, to: to, departing: departing)
    }

    func eta(from: Coordinate, to: Coordinate, departing: Date) async throws -> ETA {
        try await inner.eta(from: from, to: to, departing: departing)
    }
}

// MARK: The fixture

/// Montana, with the fixture's five drives put straight into the model's memory as answered (so nothing is asked for them), a router that
/// holds whatever else is asked, and the day settings of a store with nothing written (8:00 AM, 8 h).
@MainActor
private final class SplitMontana {
    /// What Libby to Sandpoint is in memory.
    enum Whole {
        /// Routed, with no road line (the fixture's own: the road is not known).
        case routed
        /// Routed, with an INVENTED straight line from Libby to Sandpoint (the fixture has none): the road is "known".
        case routedWithInventedLine
        /// An estimate (what the sample router answers).
        case estimate
        /// Not in memory at all.
        case absent
    }

    let m: MontanaTrip
    let routing: StepRouting
    let model: BuildModel
    let store = InMemoryCostsStore(now: { montanaNow })
    let libby: Place, sandpoint: Place, spokane: Place

    init(whole: Whole = .routed, routing: StepRouting = StepRouting(), seedFixture: Bool = true, legStore: (any PlannedLegStoring)? = nil) throws {
        let trip = try MontanaTrip()
        guard let libby = trip.places["Libby"], let sandpoint = trip.places["Sandpoint"], let spokane = trip.places["Spokane"] else {
            throw FixtureError.noPlace
        }
        trip.routingOverride = routing
        m = trip
        self.routing = routing
        model = trip.model(legStore: legStore)
        self.libby = libby
        self.sandpoint = sandpoint
        self.spokane = spokane
        model.attachCosts(store: store)
        if seedFixture {
            for (ends, drive) in montanaFixtureDrives {
                guard let (from, to) = placesOf(ends) else { continue }
                let route: Route
                switch (ends == "Libby>Sandpoint", whole) {
                case (true, .absent): continue
                case (true, .estimate): route = Route(leg: Leg.estimate(from: from.coordinate, to: to.coordinate))
                case (true, .routedWithInventedLine):
                    route = Route(path: [from.coordinate, to.coordinate], seconds: drive.seconds, meters: drive.meters)
                default: route = Route(path: [], seconds: drive.seconds, meters: drive.meters)
                }
                model.fetcher.seed(.init(leg: legKey(from, to), bucket: nil), from: from.coordinate, to: to.coordinate, route: route)
            }
        }
        model.recompute()
    }

    enum FixtureError: Error { case noPlace }

    /// The id the scheduler's legs use for a place of the trip: the start place's own id, a stop's id otherwise (a stop's id is not its place's).
    private func legKey(_ from: Place, _ to: Place) -> LegKey { LegKey(legID(from), legID(to)) }

    private func legID(_ place: Place) -> UUID { place.id == m.start.id ? place.id : m.stopID(place.name) }

    private func placesOf(_ ends: String) -> (Place, Place)? {
        let names = ends.split(separator: ">").map(String.init)
        guard names.count == 2, let from = m.places[names[0]], let to = m.places[names[1]] else { return nil }
        return (from, to)
    }

    /// The fixture's drives as the scheduler is given them, except those named ("Libby>Sandpoint").
    func fixtureLegs(excluding: Set<String> = []) -> [LegKey: Leg] {
        var out: [LegKey: Leg] = [:]
        for (ends, drive) in montanaFixtureDrives where !excluding.contains(ends) {
            guard let (from, to) = placesOf(ends) else { continue }
            out[legKey(from, to)] = Leg(from: from.coordinate, to: to.coordinate, seconds: drive.seconds, meters: drive.meters, isEstimate: false)
        }
        return out
    }

    /// Libby to Sandpoint as the fixture has it (routed, no road line) or as the invented road line has it.
    func whole(withInventedLine: Bool = false) -> Leg {
        let drive = montanaFixtureDrives["Libby>Sandpoint"] ?? (meters: 0, seconds: 0)
        return Leg(from: libby.coordinate, to: sandpoint.coordinate, seconds: drive.seconds, meters: drive.meters, isEstimate: false,
                   path: withInventedLine ? [libby.coordinate, sandpoint.coordinate] : [])
    }

    /// Drops a stop onto Sunday at `index` (Libby is 0), 30 minutes there.
    @discardableResult
    func drop(_ name: String = cafeName, at coordinate: Coordinate = cafeCoordinate, index: Int = 1) -> Place {
        let place = m.library.places.createUserSpot(name: name, coordinate: coordinate, timeZoneIdentifier: "America/Los_Angeles").value()
        let stop = m.library.trips.addStop(place, to: m.record, day: 1, session: .goldenMorning, at: index)
        m.library.trips.setKind(stop, to: .waypoint)
        m.library.trips.setDwell(stop, minutes: 30)
        model.refreshIfChanged()
        return place
    }

    /// The stop's id on the trip (a stop has its own id, apart from its place's).
    func stopID(_ name: String) throws -> UUID {
        try #require(m.library.trips.value(id: m.record.id)?.stops.first { $0.place.name == name }?.id)
    }

    /// The schedule the scheduler gives for the trip as it stands, with these legs.
    func schedule(legs: [LegKey: Leg]) throws -> TripSchedule {
        let trip = try #require(m.library.trips.value(id: m.record.id))
        return Scheduler().schedule(trip: trip, start: m.start, windows: [:], legs: legs, days: TripCostFields().daySettings(dayCount: trip.dayCount))
    }

    /// The model's plan against `expected`, entry by entry (every time, every leg, every issue).
    func expectTimeline(_ expected: TripSchedule, _ comment: Comment? = nil, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let actual = try #require(model.lastSchedule, sourceLocation: sourceLocation)
        #expect(actual.stops == expected.stops, comment, sourceLocation: sourceLocation)
    }
}

/// An instant is "to the second" when the two differ by less than a thousandth of one.
private func sameSecond(_ a: Date?, _ b: Date?) -> Bool {
    guard let a, let b else { return a == nil && b == nil }
    return abs(a.timeIntervalSince(b)) < 0.001
}

// MARK: The tests

@MainActor
@Suite("Build: a stop added into a drive is timed from the drive it splits") struct BuildSplitDriveTests {
    // MARK: 2.1 Montana, both modes

    @Test func montanaLibbyToSandpoint169464m7260sSplitForACafeWhenTheRoadIsNotKnown() throws {
        let s = try SplitMontana(whole: .routed)
        s.drop()
        let whole = s.whole()
        let halves = Leg.estimates(splitting: whole, at: cafeCoordinate)

        // The doc comment's arithmetic for a routed whole with no road line (the road is not known): a = 2,686.76 s / 52,242.6 m and
        // b = 2,420.45 s / 47,064.3 m are the house's straight-line estimates Libby to the café and the café to Sandpoint, d = 4,998.14 s /
        // 97,186.0 m the one end to end. The straight-line excess is a + b - d = 109.08 s and 2,120.9 m, so the totals are 7,260 + 109.08 =
        // 7,369.08 s and 169,464 + 2,120.9 = 171,584.9 m, shared in the proportion of a to b: ratio 7,369.08 / 5,107.21 = 1.44287.
        #expect(abs(halves.first.seconds - 3_876.67) < 0.01 && abs(halves.second.seconds - 3_492.41) < 0.01)
        #expect(abs(halves.first.meters - 90_266.0) < 1 && abs(halves.second.meters - 81_318.9) < 1)
        #expect(abs(halves.first.seconds + halves.second.seconds - 7_369.08) < 0.01)
        #expect(halves.first.isEstimate && halves.second.isEstimate)

        let cafeID = try s.stopID(cafeName), spokaneID = try s.stopID("Spokane")
        var legs = s.fixtureLegs(excluding: ["Libby>Sandpoint"])
        legs[LegKey(try s.stopID("Libby"), cafeID)] = halves.first
        legs[LegKey(cafeID, try s.stopID("Sandpoint"))] = halves.second
        let expected = try s.schedule(legs: legs)
        try s.expectTimeline(expected)

        // The rows say the same: the café's drive in, the drive on, and the day's end.
        let intoCafe = try #require(s.model.drive(into: cafeName)), intoSandpoint = try #require(s.model.drive(into: "Sandpoint"))
        #expect(sameSecond(intoCafe.leaveBy, expected.schedule(for: cafeID)?.leaveBy) && intoCafe.seconds == halves.first.seconds)
        #expect(sameSecond(s.model.stop(named: cafeName)?.arriveAbout, expected.schedule(for: cafeID)?.arriveBy))
        #expect(intoSandpoint.seconds == halves.second.seconds && intoSandpoint.meters == halves.second.meters)
        #expect(sameSecond(s.model.lastSchedule?.schedule(for: spokaneID)?.arriveBy, expected.schedule(for: spokaneID)?.arriveBy))

        // What it was before: the plain pair (44.8 min and 40.3 min, 85.1 min) read the day 37.7 min short (7,369.08 - 5,107.21 = 2,261.87 s).
        let plain = try s.schedule(legs: s.fixtureLegs(excluding: ["Libby>Sandpoint"]))
        let late = try #require(expected.schedule(for: spokaneID)?.arriveBy).timeIntervalSince(try #require(plain.schedule(for: spokaneID)?.arriveBy))
        #expect(abs(late - 2_261.87) < 0.01)
    }

    @Test func montanaLibbyToSandpoint169464m7260sSplitForACafeAlongAnInventedStraightRoadLine() throws {
        // The fixture has no road line; this one is INVENTED (a straight line from Libby to Sandpoint) so the road is "known".
        let s = try SplitMontana(whole: .routedWithInventedLine)
        s.drop()
        let whole = s.whole(withInventedLine: true)
        let halves = Leg.estimates(splitting: whole, at: cafeCoordinate)

        // The doc comment's arithmetic for a known road: the café projects onto the line at f = 0.52755 of its length, c = 7,965 m off it
        // (whole metres), so m = 39 x 7,965 / 17,500 = 17.75 -> 18 min, the run out or back is 30 x 18 = 540 s and 1.3 x 7,965 = 10,354.5 m.
        // The totals are 7,260 + 2 x 540 = 8,340 s and 169,464 + 2 x 10,354.5 = 190,173 m. f >= 0.5, so the first half is computed from its
        // share, 7,260 x 0.52755 + 540 = 4,370.0 s and 169,464 x 0.52755 + 10,354.5 = 99,755.1 m, and the second is the rest, 3,970.0 s.
        #expect(abs(halves.first.seconds - 4_370.0) < 0.01 && abs(halves.second.seconds - 3_970.0) < 0.01)
        #expect(abs(halves.first.meters - 99_755.1) < 1 && abs(halves.first.meters + halves.second.meters - 190_173) < 1e-6)
        #expect(halves.first.seconds + halves.second.seconds == 8_340)

        var legs = s.fixtureLegs(excluding: ["Libby>Sandpoint"])
        legs[LegKey(try s.stopID("Libby"), try s.stopID(cafeName))] = halves.first
        legs[LegKey(try s.stopID(cafeName), try s.stopID("Sandpoint"))] = halves.second
        let expected = try s.schedule(legs: legs)
        try s.expectTimeline(expected)
        let cafeID = try s.stopID(cafeName), spokaneID = try s.stopID("Spokane")
        #expect(sameSecond(s.model.drive(into: cafeName)?.leaveBy, expected.schedule(for: cafeID)?.leaveBy))
        #expect(sameSecond(s.model.stop(named: cafeName)?.arriveAbout, expected.schedule(for: cafeID)?.arriveBy))
        #expect(sameSecond(s.model.lastSchedule?.schedule(for: spokaneID)?.arriveBy, expected.schedule(for: spokaneID)?.arriveBy))
        // The two modes differ for the same café: 8,340 s against 7,369 s of driving between Libby and Sandpoint.
        let other = Leg.estimates(splitting: s.whole(), at: cafeCoordinate)
        #expect(halves.first.seconds + halves.second.seconds > other.first.seconds + other.second.seconds + 900)
    }

    // MARK: Loading and labels stay as they are

    @Test func aSplitDriveIsStillLoadingAndStillAnEstimateInEveryLabelAndTheCostsKnowItIsPending() async throws {
        let s = try SplitMontana(whole: .routed)
        let costs = TripCostsModel(tripID: s.m.record.id, store: s.store, regional: .off, now: { montanaNow }, timeZone: montanaDenver,
                                   locale: Locale(identifier: "en_US"), unit: .miles)
        s.model.attachCosts(store: s.store, model: costs)
        s.model.open()
        let cafe = s.drop()
        // Where each is derived: a drive row's state comes from the fetcher's lookup state (BuildModel.recompute, `states[pair]`); the
        // model's isLoadingDrives from `fetcher.isLoading(wants)`; the cost model's `pending` from the same states; "Drives estimated" from
        // `Leg.isEstimate` of the legs the plan holds (the header's `drivingIncludesEstimate`, a day header's `hasEstimatedDrive`, a
        // drive row's `isEstimate`). None of them reads the split, which is only the legs handed to the scheduler.
        #expect(await turns { s.routing.calls.count == 2 })
        let into = try #require(s.model.drive(into: cafeName)), onward = try #require(s.model.drive(into: "Sandpoint"))
        #expect(into.state == .loading && onward.state == .loading)
        #expect(into.isEstimate && onward.isEstimate)
        #expect(s.model.isLoadingDrives && s.model.header?.drivingIncludesEstimate == true)
        #expect(s.model.dayHeaders().last?.hasEstimatedDrive == true)
        let basis = try #require(costs.basis)
        let pendingIDs: Set<UUID> = [try s.stopID(cafeName), try s.stopID("Sandpoint")]
        #expect(basis.pending == pendingIDs)
        #expect(s.routing.calls == [.init(from: s.libby.coordinate, to: cafe.coordinate), .init(from: cafe.coordinate, to: s.sandpoint.coordinate)])
        // The estimate goes on being one when the router answers: the answers are routed, the rows say so.
        s.routing.releaseAll()
        #expect(await turns { s.model.drive(into: cafeName)?.state == .ready && s.model.drive(into: "Sandpoint")?.state == .ready })
        #expect(s.model.drive(into: cafeName)?.isEstimate == false && s.model.drive(into: "Sandpoint")?.isEstimate == false)
        #expect(!s.model.isLoadingDrives && s.model.header?.drivingIncludesEstimate == false)
    }

    // MARK: 2.2 A second stop in the same drive

    @Test func aSecondStopDroppedIntoTheSameDriveHasPlainEstimatesForBothOfItsDrivesAndTheFirstStopsSplitIsGone() throws {
        let s = try SplitMontana(whole: .routed)
        let first = s.drop(cafeName, at: cafeCoordinate, index: 1)
        let secondCoordinate = Coordinate(latitude: 48.36, longitude: -116.30)
        let second = s.drop("Second Stop", at: secondCoordinate, index: 2)
        // Libby, first, second, Sandpoint: first's neighbours are Libby and second, second's are first and Sandpoint: Iter holds neither
        // drive, so every drive of the three is the plain straight-line estimate of its ends.
        var legs = s.fixtureLegs(excluding: ["Libby>Sandpoint"])
        let ids = try ["Libby", cafeName, "Second Stop", "Sandpoint"].map(s.stopID)
        let places = [s.libby, first, second, s.sandpoint]
        for index in 0..<3 { legs[LegKey(ids[index], ids[index + 1])] = Leg.estimate(from: places[index].coordinate, to: places[index + 1].coordinate) }
        let explicit = try s.schedule(legs: legs)
        let plainOnly = try s.schedule(legs: s.fixtureLegs(excluding: ["Libby>Sandpoint"]))
        #expect(explicit.stops == plainOnly.stops, "the explicit plain pairs are what the scheduler falls back to")
        try s.expectTimeline(plainOnly)
        for (index, name) in [cafeName, "Second Stop", "Sandpoint"].enumerated() {
            let drive = try #require(s.model.drive(into: name))
            let plain = Leg.estimate(from: places[index].coordinate, to: places[index + 1].coordinate)
            #expect(drive.seconds == plain.seconds && drive.meters == plain.meters && drive.isEstimate, "the drive into \(name)")
        }
    }

    // MARK: 2.3 One drive answered

    @Test func whenTheRouterAnswersTheFirstDriveTheTimelineTakesItAndTheOtherIsThePlainEstimateWithNoRequestForTheWholeDrive() async throws {
        let s = try SplitMontana(whole: .routed)
        let cafe = s.drop()
        let cafeID = try s.stopID(cafeName), libbyID = try s.stopID("Libby")
        // Libby to the café answered, routed: 2,880 s and 60,000 m (invented figures).
        s.model.fetcher.seed(.init(leg: LegKey(libbyID, cafeID), bucket: nil), from: s.libby.coordinate, to: cafe.coordinate,
                             route: Route(path: [], seconds: 2_880, meters: 60_000))
        s.model.recompute()
        var legs = s.fixtureLegs(excluding: ["Libby>Sandpoint"])
        legs[LegKey(libbyID, cafeID)] = Leg(from: s.libby.coordinate, to: cafe.coordinate, seconds: 2_880, meters: 60_000, isEstimate: false)
        // The café to Sandpoint is not answered and falls back to the plain estimate, as it did before this change: no half of a split.
        let expected = try s.schedule(legs: legs)
        try s.expectTimeline(expected)
        let onward = try #require(s.model.drive(into: "Sandpoint"))
        let plain = Leg.estimate(from: cafe.coordinate, to: s.sandpoint.coordinate)
        #expect(onward.seconds == plain.seconds && onward.isEstimate && onward.state == .loading)
        let into = try #require(s.model.drive(into: cafeName))
        #expect(into.seconds == 2_880 && !into.isEstimate && into.state == .ready)
        // Opened, the model asks for the one drive it does not have, and never for Libby to Sandpoint.
        s.model.open()
        #expect(await turns { !s.routing.calls.isEmpty })
        #expect(s.routing.calls == [.init(from: cafe.coordinate, to: s.sandpoint.coordinate)])
    }

    // MARK: 2.4 A moved place

    @Test func whenLibbyHasMovedSinceTheDriveWasAnsweredThereIsNoSplit() throws {
        let s = try SplitMontana(whole: .routed)
        let record = try #require(s.m.library.places.place(id: s.libby.id))
        let moved = Coordinate(latitude: s.libby.coordinate.latitude + 0.02, longitude: s.libby.coordinate.longitude)
        s.m.library.places.moveSpot(record, to: moved)
        let cafe = s.drop()
        // The drive held was between Libby where she was and Sandpoint: with Libby elsewhere, `DriveFetcher.leg(for:from:to:)` has none.
        let libbyNow = try #require(s.m.library.places.value(id: s.libby.id))
        #expect(libbyNow.coordinate == moved)
        let legs = s.fixtureLegs(excluding: ["Libby>Sandpoint", "Lodge at Whitefish Lake>Libby"])
        try s.expectTimeline(try s.schedule(legs: legs))
        let into = try #require(s.model.drive(into: cafeName)), onward = try #require(s.model.drive(into: "Sandpoint"))
        let a = Leg.estimate(from: moved, to: cafe.coordinate), b = Leg.estimate(from: cafe.coordinate, to: s.sandpoint.coordinate)
        #expect(into.seconds == a.seconds && onward.seconds == b.seconds && into.isEstimate && onward.isEstimate)
    }

    // MARK: 2.5 Nothing is kept for Go

    @Test func noHalfOfASplitReachesThePlannedLegsEvenWhenNothingIsLoadingAndTheStoreIsWritten() async throws {
        let store = InMemoryPlannedLegStore()
        let failing = FakeRouting()
        failing.setFailure(SourceError.outsideCoverage)
        let s = try SplitMontana(whole: .routed, routing: StepRouting(inner: failing), legStore: store)
        let cafe = s.drop()
        s.model.open()
        s.routing.releaseAll()
        // Both of the café's drives end as "no route" (final), so nothing is loading and the plan's real drives are written for Go: the
        // five of the fixture that are still pairs of this trip, and neither half of the split (the timeline still uses the split).
        #expect(await turns { !s.model.drivesPending && s.routing.calls.count == 2 })
        #expect(await turns { store.saveCount > 0 })
        let saved = try #require(store.load(tripID: s.m.record.id))
        let cafeID = try s.stopID(cafeName)
        #expect(saved.entries.allSatisfy { !$0.leg.isEstimate })
        #expect(!saved.entries.contains { $0.from == cafeID || $0.to == cafeID })
        #expect(saved.entries.count == 4)
        let halves = Leg.estimates(splitting: s.whole(), at: cafe.coordinate)
        #expect(s.model.drive(into: cafeName)?.seconds == halves.first.seconds)
    }

    // MARK: 2.6 With nothing, or an estimate, in memory

    @Test func withNoDriveInMemoryBetweenTheNeighboursNothingChangesFromToday() throws {
        let s = try SplitMontana(whole: .absent)
        s.drop()
        let plain = try s.schedule(legs: s.fixtureLegs(excluding: ["Libby>Sandpoint"]))
        try s.expectTimeline(plain)
    }

    @Test func withAnEstimateInMemoryTheCafeAndTheDaysEndEqualTodaysPlainPairToTheSecond() throws {
        let s = try SplitMontana(whole: .estimate)
        s.drop()
        let plain = try s.schedule(legs: s.fixtureLegs(excluding: ["Libby>Sandpoint"]))
        let actual = try #require(s.model.lastSchedule)
        let cafeID = try s.stopID(cafeName), spokaneID = try s.stopID("Spokane")
        for id in [cafeID, spokaneID, try s.stopID("Sandpoint")] {
            #expect(sameSecond(actual.schedule(for: id)?.arriveBy, plain.schedule(for: id)?.arriveBy))
            #expect(sameSecond(actual.schedule(for: id)?.leaveBy, plain.schedule(for: id)?.leaveBy))
            #expect(sameSecond(actual.schedule(for: id)?.departAt, plain.schedule(for: id)?.departAt))
        }
    }

    // MARK: 2.7 At most one split writes a drive

    @Test func aDriveIsWrittenByAtMostOneSplitWhenTheMemoryHoldsTwoWholesFromEarlierOrders() throws {
        let s = try SplitMontana(whole: .routed)
        let first = s.drop(cafeName, at: cafeCoordinate, index: 1)
        let second = s.drop("Second Stop", at: Coordinate(latitude: 48.36, longitude: -116.30), index: 2)
        let ids = try ["Libby", cafeName, "Second Stop", "Sandpoint"].map(s.stopID)
        // From earlier orders the memory holds Libby to the second stop (routed, 4,000 s and 95,000 m, invented) and the first stop to
        // Sandpoint (routed, 3,000 s and 70,000 m, invented), though neither is a drive of the trip as it stands now.
        s.model.fetcher.seed(.init(leg: LegKey(ids[0], ids[2]), bucket: nil), from: s.libby.coordinate, to: second.coordinate,
                             route: Route(path: [], seconds: 4_000, meters: 95_000))
        s.model.fetcher.seed(.init(leg: LegKey(ids[1], ids[3]), bucket: nil), from: first.coordinate, to: s.sandpoint.coordinate,
                             route: Route(path: [], seconds: 3_000, meters: 70_000))
        s.model.recompute()
        // The first stop is worked first: neighbours Libby and the second stop, whole Libby to second, split at the first. That writes
        // Libby to first and first to second. The second stop's neighbours are the first stop and Sandpoint, whole first to Sandpoint
        // held, but its first drive, first to second, is already written, so it is not split: second to Sandpoint is the plain estimate.
        let whole = Leg(from: s.libby.coordinate, to: second.coordinate, seconds: 4_000, meters: 95_000, isEstimate: false)
        let halves = Leg.estimates(splitting: whole, at: first.coordinate)
        var legs = s.fixtureLegs(excluding: ["Libby>Sandpoint"])
        legs[LegKey(ids[0], ids[1])] = halves.first
        legs[LegKey(ids[1], ids[2])] = halves.second
        try s.expectTimeline(try s.schedule(legs: legs))
        let last = try #require(s.model.drive(into: "Sandpoint"))
        let plain = Leg.estimate(from: second.coordinate, to: s.sandpoint.coordinate)
        #expect(last.seconds == plain.seconds && last.isEstimate)
    }

    // MARK: 2.8 What path a leg carries

    @Test func aLegFromTheRoutersMemoryCarriesTheRoutersPathAndARelaunchHasNoMemoryToSplit() async throws {
        // Read, then pinned. In memory the fetcher hands out the router's `Route.path` as the leg's `path` (`DriveFetcher.leg(for:from:to:)`):
        // Apple's router (`MapKitDirectionsMapping.route`, IterSourcesLive) gives the polyline thinned to at most 400 points, or the two
        // end points `[from, to]` when MapKit gave none, and says `isEstimate: false` either way (so a straight two-point "road" is read as
        // a known road: reported). `DriveFetcher.seed` is called only by the previews (`BuildPreviewData`), never from `PlannedLegs`, which
        // is in memory only (`InMemoryPlannedLegStore`); so after a relaunch the fetcher is empty and no whole drive is held, until the
        // router answers again: a relaunch gives no split, and a seeded leg carries whatever path its seeder gave it.
        let store = InMemoryPlannedLegStore()
        let first = try SplitMontana(whole: .routed, legStore: store)
        let libbyID = try first.stopID("Libby"), sandpointID = try first.stopID("Sandpoint")
        let key = DriveFetcher.Key(leg: LegKey(libbyID, sandpointID), bucket: nil)
        // (1) Answered by a router: the FakeRouting formula's path (two points here), carried through.
        let router = FakeRouting()
        router.setPathPoints(5)
        let routed = try await router.route(from: first.libby.coordinate, to: first.sandpoint.coordinate, departing: nil)
        first.model.fetcher.seed(key, from: first.libby.coordinate, to: first.sandpoint.coordinate, route: routed)
        #expect(first.model.fetcher.leg(for: key, from: first.libby.coordinate, to: first.sandpoint.coordinate)?.path.count == 5)
        // (2) After a relaunch: a new model for the same trip with the same planned legs in the store has nothing in memory.
        let planned = PlannedLegs(tripID: first.m.record.id, entries: [PlannedLegs.Entry(
            from: libbyID, to: sandpointID, computedAt: montanaNow,
            leg: Leg(from: first.libby.coordinate, to: first.sandpoint.coordinate, seconds: 7_260, meters: 169_464, isEstimate: false,
                     path: [first.libby.coordinate, first.sandpoint.coordinate]))])
        store.save(planned)
        let again = first.m.model(legStore: store)
        #expect(again.fetcher.leg(for: key, from: first.libby.coordinate, to: first.sandpoint.coordinate) == nil)
        #expect(again.fetcher.fetches.isEmpty)
    }
}

// MARK: 2.9 A measurement

/// What the day reads at one moment: the café's arrival, its leave-by, and the day's end (Spokane's arrival).
private struct Reading: Equatable {
    var cafeArrival: Date?, cafeLeaveBy: Date?, dayEnd: Date?
}

@MainActor
private func reading(_ s: SplitMontana) throws -> Reading {
    let cafe = try s.stopID(cafeName), spokane = try s.stopID("Spokane")
    let schedule = s.model.lastSchedule
    return Reading(cafeArrival: schedule?.schedule(for: cafe)?.arriveBy, cafeLeaveBy: schedule?.schedule(for: cafe)?.leaveBy,
                   dayEnd: schedule?.schedule(for: spokane)?.arriveBy)
}

@MainActor
@Suite("Build: a stop added into a drive, measured from the drop to both answers") struct BuildSplitDriveMeasurementTests {
    /// MEASURED (not a rule; RULINGS 06:53Z item 9), on 22 Dec at 18:11Z. With the live timing's spacing and coalescing (the sleeps return at
    /// once: no clock) and a router that holds each answer until the test lets it go, one at a time, after a stop is dropped into
    /// Libby to Sandpoint (the fixture's routed drive, no road line): ONE row update is published for the drop (the first frame, the
    /// split) and ONE for each of the two answers, three in all, two of them after the drop. Between the answers the day reads, against
    /// the first frame: the café arrives 1,787 s earlier (the routed first drive replaces its half of the split, and from here on the café
    /// reads as it will finally read) and the day ends 2,859 s earlier (the café's second drive is now the plain estimate, as A47 says
    /// when one real drive has answered: 2,420 s where the split had 3,492 s). When the second answers, only the day's end moves, 538 s
    /// earlier. The figures come from the stub's formula router (25 m/s), not from Apple's; what is measured is the order and the count.
    @Test func measureTheFixtureRoutedWholeAndAFormulaRouterAnsweringOneAtATime() async throws {
        let s = try SplitMontana(whole: .routed)
        s.model.open()
        let before = s.model.rowsPublishCount
        let cafe = s.drop()
        let first = try reading(s)
        let afterDrop = s.model.rowsPublishCount
        #expect(await turns { s.routing.calls.count == 2 })
        #expect(s.routing.waitingCount == 2)
        s.routing.release()
        #expect(await turns { s.model.drive(into: cafeName)?.state == .ready })
        let between = try reading(s)
        let afterOne = s.model.rowsPublishCount
        s.routing.release()
        #expect(await turns { s.model.drive(into: "Sandpoint")?.state == .ready })
        let last = try reading(s)
        let afterTwo = s.model.rowsPublishCount

        #expect(afterDrop - before == 1 && afterOne - afterDrop == 1 && afterTwo - afterOne == 1)
        // What the day reads, from the stub's own answers and the split and plain figures, to a thousandth of a second.
        let halves = Leg.estimates(splitting: s.whole(), at: cafe.coordinate)
        let routedFirst = try await FakeRouting().route(from: s.libby.coordinate, to: cafe.coordinate, departing: nil).seconds
        let routedSecond = try await FakeRouting().route(from: cafe.coordinate, to: s.sandpoint.coordinate, departing: nil).seconds
        let plainSecond = Leg.estimate(from: cafe.coordinate, to: s.sandpoint.coordinate).seconds
        func shift(_ later: Date?, _ earlier: Date?) -> Double { (later ?? .distantPast).timeIntervalSince(earlier ?? .distantFuture) }
        #expect(abs(shift(between.cafeArrival, first.cafeArrival) - (routedFirst - halves.first.seconds)) < 0.001)
        #expect(abs(shift(between.dayEnd, first.dayEnd) - (routedFirst + plainSecond - halves.first.seconds - halves.second.seconds)) < 0.001)
        #expect(sameSecond(last.cafeArrival, between.cafeArrival))
        #expect(abs(shift(last.dayEnd, between.dayEnd) - (routedSecond - plainSecond)) < 0.001)
    }

    /// MEASURED, same day. With a router that answers every drive with the house's straight-line estimate (`EstimateOnlyRouting`), the whole
    /// Libby to Sandpoint in memory is an estimate and the split of an estimate is exactly the plain pair: nothing is split, the day reads the
    /// same at the drop and after both answers (to the second), and two row updates are published after the drop (the two answers, which only
    /// change the rows' state from loading to ready). It is not `SampleRouting`: since the rig's commits 45193397 and d8e54a6b the sample router
    /// answers the Montana fixture's five drives, Libby to Sandpoint among them, with the fixture's routed legs, so the whole would not be an estimate.
    @Test func measureTheSampleRouterWhereTheWholeIsAnEstimateAndNothingIsSplit() async throws {
        let routing = StepRouting(inner: EstimateOnlyRouting())
        let s = try SplitMontana(whole: .absent, routing: routing, seedFixture: false)
        s.model.open()
        routing.releaseAll()
        #expect(await turns { s.model.refreshIfChanged(); return !s.model.drivesPending })
        let cafe = s.drop()
        let first = try reading(s)
        let afterDrop = s.model.rowsPublishCount
        #expect(await turns { s.model.refreshIfChanged(); return !s.model.drivesPending && routing.calls.count >= 7 })
        let last = try reading(s)
        let afterAll = s.model.rowsPublishCount
        let plain = Leg.estimate(from: s.libby.coordinate, to: cafe.coordinate)
        #expect(afterAll - afterDrop == 2)
        #expect(sameSecond(first.cafeArrival, last.cafeArrival) && sameSecond(first.cafeLeaveBy, last.cafeLeaveBy) && sameSecond(first.dayEnd, last.dayEnd))
        #expect(s.model.drive(into: cafeName)?.seconds == plain.seconds)
    }
}
