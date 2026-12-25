import Foundation
import IterCosts
import IterModel
import IterStore

/// `-IterSeedTrip montana`: the Montana Loop of SAMPLE-DATA section 6 in an in-memory library, for the owner's shots and the rig's smoke
/// runs. The rig (`Rig/Shared/MontanaLoad.swift`, Debug and `ITER_RIG` builds) calls `seedIfRequested` once, after the container is built
/// and before any model reads the library; this file holds everything that can be tested without an app.
///
/// What it seeds: "Montana Loop", Sat, Jun 12 to Sun, Jun 13, 2027; Great Falls as the start place; Logan Pass (2 h) and the Lodge at
/// Whitefish Lake on day 1; Libby (15 min), Kootenai Falls (45 min), Sandpoint (Pacific time) and Spokane on day 2. Every place is the
/// sample's own (origin user): nothing from Apple Maps, no Place ID. The coordinates are the fixture's (`CostsPreviewData.montana()`,
/// `IterCostsTests/Fixtures/montana.json`).
///
/// The costs store's half: when the container has one (`AppContainer.costsStore`: sample data over an in-memory store), the fixture's `seed`
/// goes into it through `CostsStoring` with no undo manager: the Camry as the default vehicle, each stop's role, the lodge's night, price
/// and booking (WF-2231, $189.00), and Kootenai Falls' Skip, so the scheduler bridges Libby to Sandpoint (the fixture's fourth drive) and the
/// trip reads the sheet's 10 h 17 min and 501.2 mi. The fixture names its stops, not their ids, so a library stop takes the fields of the
/// fixture stop of the same name. A container with no costs store gets the trip alone, and the outcome says so. (The vehicle's
/// `createdAt` and `updatedAt` are the container's clock: a write through the protocol stamps them, the fixture's are Jun 11.)
///
/// The router half is `SampleRouting`: the five drives of the fixture are answered with the fixture's metres and seconds, routed, whatever
/// switch is on; every other pair is the straight-line estimate it always was.
public enum MontanaSample {
    /// The switch's value: `-IterSeedTrip montana` (any case). `-IterSeedTrip YES` is the Canyon Country sample (`LaunchOptions.seedTrip`).
    public static let switchValue = "montana"
    public static let tripName = "Montana Loop"

    /// The fixture's five drives, in trip order: Great Falls to Logan Pass, Logan Pass to the lodge, the lodge to Libby, Libby to Sandpoint
    /// (it bridges Kootenai Falls once that stop is skipped), Sandpoint to Spokane. Read from the cost fixture, so the router and the
    /// costs agree; `MontanaSampleTests` pins the figures.
    static let fixtureLegs: [Leg] = TripCostInputs.drives(CostsPreviewData.montana().layout).compactMap(\.leg).map {
        Leg(from: $0.from, to: $0.to, seconds: $0.seconds, meters: $0.meters, isEstimate: false, path: [$0.from, $0.to])
    }

    /// The fixture's drive between two points, when they are its end points (within about a metre), else nil.
    static func fixtureLeg(from: Coordinate, to: Coordinate) -> Leg? {
        fixtureLegs.first { same($0.from, from) && same($0.to, to) }
    }

    private static func same(_ a: Coordinate, _ b: Coordinate) -> Bool {
        abs(a.latitude - b.latitude) < 0.000_01 && abs(a.longitude - b.longitude) < 0.000_01
    }

    /// Whether the process's switches ask for the Montana sample. Read from the raw arguments: `LaunchOptions` takes `-IterSeedTrip` as a
    /// yes or no for the Canyon Country sample and reads "montana" as no.
    public static func isRequested(in arguments: [String]) -> Bool {
        guard let index = arguments.firstIndex(of: "-IterSeedTrip"), index + 1 < arguments.count else { return false }
        return arguments[index + 1].lowercased() == switchValue
    }

    public enum Outcome: Equatable, Sendable {
        case notRequested
        /// The switch is on and the store is not in memory: nothing was written.
        case refused(String)
        /// `costs`: the container had a costs store and the fixture's costs are in it.
        case seeded(tripID: UUID, costs: Bool)
    }

    /// Seeds the trip if the switch is present and the store is in memory. Never writes into a file store.
    @MainActor @discardableResult
    public static func seedIfRequested(_ container: AppContainer) -> Outcome {
        guard isRequested(in: container.options.arguments) else { return .notRequested }
        guard container.options.inMemoryStore else {
            return .refused("-IterSeedTrip montana ignored (it needs -IterInMemoryStore YES)")
        }
        let tripID = seed(into: container.library)
        guard let store = container.costsStore else { return .seeded(tripID: tripID, costs: false) }
        seedCosts(into: store, library: container.library, tripID: tripID)
        return .seeded(tripID: tripID, costs: true)
    }

    /// The fixture's costs, into any costs store, for the seeded trip `tripID` of `library`.
    @MainActor
    public static func seedCosts(into store: any CostsStoring, library: LibraryStore, tripID: UUID) {
        let fixture = CostsPreviewData.montana()
        guard let trip = library.trips.value(id: tripID) else { return }
        var stopIDs: [String: UUID] = [:]
        for stop in trip.stops { stopIDs[stop.place.name] = stop.id }
        for (fixtureID, fields) in fixture.seed.stops {
            guard let name = fixture.stopNames[fixtureID], let id = stopIDs[name] else { continue }
            store.setStopCosts(fields, for: id, actionName: "Seed Stop Costs", undoManager: nil)
        }
        for (_, fields) in fixture.seed.trips { store.setTripCosts(fields, for: tripID, actionName: "Seed Trip Costs", undoManager: nil) }
        // Kootenai Falls is the trip's one stop the fixture does not have: skipped on the web, and here.
        if let id = stopIDs["Kootenai Falls"] { store.setStopCosts(StopCostFields(isSkipped: true), for: id, actionName: "Skip Stop", undoManager: nil) }
        for garage in fixture.seed.vehicles {
            store.saveVehicle(garage.vehicle, makeDefault: garage.isDefault, actionName: "Seed Vehicle", undoManager: nil)
        }
        if let gas = fixture.seed.lastPrices.gasMilli { store.setLastPrice(milli: gas, for: .gallons) }
        if let electricity = fixture.seed.lastPrices.electricityMilli { store.setLastPrice(milli: electricity, for: .kilowattHours) }
    }

    /// The trip itself, into any library. Returns its id.
    @MainActor @discardableResult
    public static func seed(into library: LibraryStore) -> UUID {
        let denver = "America/Denver", pacific = "America/Los_Angeles"
        let start = library.places.createUserSpot(name: "Great Falls", locality: "Great Falls, MT",
                                                  coordinate: Coordinate(latitude: 47.50024, longitude: -111.30081),
                                                  timeZoneIdentifier: denver, category: .urban)
        let trip = library.trips.create(name: tripName, startDay: LocalDay(year: 2027, month: 6, day: 12), dayCount: 2)
        library.trips.setStartPlace(trip, to: start.id)
        func add(_ name: String, _ locality: String, _ latitude: Double, _ longitude: Double, zone: String, day: Int, kind: StopKind,
                 dwell: Int, category: PlaceCategory = .landscape) {
            let place = library.places.createUserSpot(name: name, locality: locality, coordinate: Coordinate(latitude: latitude, longitude: longitude),
                                                      timeZoneIdentifier: zone, category: category)
            let stop = library.trips.addStop(place.value(), to: trip, day: day, session: .goldenMorning)
            library.trips.setKind(stop, to: kind)
            library.trips.setDwell(stop, minutes: dwell)
        }
        add("Logan Pass", "Glacier National Park, MT", 48.69627, -113.71811, zone: denver, day: 0, kind: .waypoint, dwell: 120)
        add("Lodge at Whitefish Lake", "Whitefish, MT", 48.41107, -114.33763, zone: denver, day: 0, kind: .lodging, dwell: 0, category: .urban)
        add("Libby", "Libby, MT", 48.38829, -115.556, zone: denver, day: 1, kind: .waypoint, dwell: 15, category: .street)
        add("Kootenai Falls", "Libby, MT", 48.45556, -115.76472, zone: denver, day: 1, kind: .waypoint, dwell: 45)
        add("Sandpoint", "Sandpoint, ID", 48.27659, -116.55325, zone: pacific, day: 1, kind: .waypoint, dwell: 0, category: .urban)
        add("Spokane", "Spokane, WA", 47.65878, -117.42605, zone: pacific, day: 1, kind: .waypoint, dwell: 0, category: .urban)
        library.flush()
        return trip.id
    }
}
