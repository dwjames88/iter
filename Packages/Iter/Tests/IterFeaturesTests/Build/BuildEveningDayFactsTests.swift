import Foundation
import Testing
import IterCosts
import IterModel
import IterPlan
import IterSky
import IterStore
@testable import IterFeatures

// B2b item 1.3: `BuildModel.dayFacts` with an evening-before default, through a model with a costs store attached (the other tests of the
// evening drive call `DayScheduleFacts.make` on a schedule made in the test). Everything here is a waypoint, so no light is read.

private let denver = TimeZone(identifier: "America/Denver")!

/// Home, then on day 0 a stop "Ann" (1 h there), on day 1 "Bee" (due 9:00 AM, 30 min there) and "Cee", with the trip's default for the
/// transfer into day 1 set to the evening before. The router is the Build tests' formula (1.3 x the straight line at 25 m/s).
@MainActor
private final class EveningModelFixture {
    let library: LibraryStore
    let record: TripRecord
    let home: Place
    let routing = FakeRouting()
    let store = InMemoryCostsStore(now: { montanaNow })
    private(set) var stops: [Stop] = []
    private var made: [BuildModel] = []

    init() throws {
        library = LibraryStore(container: try IterStoreSchema.makeInMemoryContainer(), clock: { montanaNow })
        home = library.places.createUserSpot(name: "Home", coordinate: Coordinate(latitude: 40.0, longitude: -105.0), timeZoneIdentifier: denver.identifier).value()
        record = library.trips.create(name: "Evening", startDay: montanaFirstDay, dayCount: 2)
        library.trips.setStartPlace(record, to: home.id)
        add("Ann", 40.5, day: 0, dwell: 60)
        add("Bee", 42.5, day: 1, dwell: 30, due: LocalTime(hour: 9, minute: 0))
        add("Cee", 42.8, day: 1, dwell: 0)
        library.trips.setTransferTiming(record, intoDay: 1, to: .eveningBefore)
        stops = library.trips.value(id: record.id)?.stops ?? []
    }

    private func add(_ name: String, _ latitude: Double, day: Int, dwell: Int, due: LocalTime? = nil) {
        let place = library.places.createUserSpot(name: name, coordinate: Coordinate(latitude: latitude, longitude: -105.0),
                                                  timeZoneIdentifier: denver.identifier).value()
        let stop = library.trips.addStop(place, to: record, day: day, session: .goldenMorning)
        library.trips.setKind(stop, to: .waypoint)
        library.trips.setDwell(stop, minutes: dwell)
        if let due { library.trips.setFixedArrival(stop, to: due) }
    }

    func model() -> BuildModel {
        let model = BuildModel(tripID: record.id, library: library, conditions: FakeConditions(), packs: nil, routing: routing, now: { montanaNow },
                               engine: LightEngine(ephemeris: MemoizedEphemeris.shared), timing: BuildTiming(sleep: { _ in }))
        made.append(model)
        return model
    }

    isolated deinit { for model in made { model.close() } }

    /// What the router answers for a pair: 1.3 x the straight line, at 25 m/s.
    func leg(_ a: Place, _ b: Place) -> Leg {
        let meters = a.coordinate.distance(to: b.coordinate) * 1.3
        return Leg(from: a.coordinate, to: b.coordinate, seconds: meters / 25, meters: meters, isEstimate: false)
    }
}

@MainActor
@Suite("Build: day facts through the model with an evening-before default") struct BuildEveningDayFactsTests {
    @Test func theModelPublishesTheEveningDriveOnTheDayThatMakesItAndEveryDayAsMakeGivesIt() async throws {
        let f = try EveningModelFixture()
        let model = f.model()
        model.attachCosts(store: f.store)
        model.open()
        #expect(await turns { model.refreshIfChanged(); return !model.drivesPending })

        // The fixture says what it claims: the default is stored, the scheduler used it for Bee.
        let trip = try #require(f.library.trips.value(id: f.record.id))
        #expect(trip.transferTiming(intoDay: 1) == .eveningBefore)
        let ann = trip.stops[0].place, bee = trip.stops[1].place, cee = trip.stops[2].place
        #expect(model.lastSchedule?.schedule(for: trip.stops[1].id)?.transferTiming == .eveningBefore)

        // The same plan made in the test, from the router's formula: the model's facts are `make`'s on that schedule, day by day.
        let legs = [LegKey(f.home.id, trip.stops[0].id): f.leg(f.home, ann), LegKey(trip.stops[0].id, trip.stops[1].id): f.leg(ann, bee),
                    LegKey(trip.stops[1].id, trip.stops[2].id): f.leg(bee, cee)]
        let settings = TripCostFields().daySettings(dayCount: 2)
        let schedule = Scheduler().schedule(trip: trip, start: f.home, windows: [:], legs: legs, days: settings)
        let expected = (0..<2).compactMap {
            DayScheduleFacts.make(day: $0, trip: trip, start: f.home, skipped: [], schedule: schedule, settings: settings)
        }
        #expect(model.dayFacts == expected)

        // And what those facts say: day 0 ends with the drive to Bee (about, 8:00 start + Ann's drive + her hour + the drive), day 1 opens at Bee.
        let day0 = model.dayFacts[0], day1 = model.dayFacts[1]
        let annDrive = legs[LegKey(f.home.id, trip.stops[0].id)]?.seconds ?? 0, beeDrive = legs[LegKey(trip.stops[0].id, trip.stops[1].id)]?.seconds ?? 0
        let eight = montanaFirstDay.start(in: denver).addingTimeInterval(8 * 3_600)
        // Added in the scheduler's order (arrive, then the stay, then the drive), so the instants are equal, not close.
        let leaveAnn = eight.addingTimeInterval(annDrive).addingTimeInterval(3_600)
        #expect(day0.routeFrom == "Home" && day0.routeTo == "Bee" && day0.stops == 1)
        #expect(day0.leave == eight && day0.arrive == leaveAnn.addingTimeInterval(beeDrive) && day0.arriveIsAbout && day0.arriveZone == denver)
        #expect(day1.routeFrom == "Bee" && day1.routeTo == "Cee" && day1.stops == 2 && day1.flags.isEmpty)
        #expect(day1.leave == montanaFirstDay.adding(days: 1).start(in: denver).addingTimeInterval(9.5 * 3_600))
        #expect(day1.arriveIsAbout)
    }

    @Test func anEditOfTheDefaultMovesTheFactsBackToTheMorningRule() async throws {
        // The same trip with the default put back to Morning Of: day 0 ends at Ann and day 1 opens at Ann.
        let f = try EveningModelFixture()
        let model = f.model()
        model.attachCosts(store: f.store)
        model.open()
        #expect(await turns { model.refreshIfChanged(); return !model.drivesPending })
        #expect(model.dayFacts[0].routeTo == "Bee")
        f.library.trips.setTransferTiming(f.record, intoDay: 1, to: .morning)
        model.refreshIfChanged()
        #expect(model.dayFacts[0].routeTo == "Ann" && model.dayFacts[1].routeFrom == "Ann")
    }
}

/// Lets the main actor and the drive tasks run, one turn at a time, until `condition` holds or the budget of turns is spent. No clock.
@MainActor func turns(budget: Int = 200_000, until condition: () -> Bool) async -> Bool {
    for _ in 0..<budget {
        if condition() { return true }
        await Task.yield()
    }
    return condition()
}
