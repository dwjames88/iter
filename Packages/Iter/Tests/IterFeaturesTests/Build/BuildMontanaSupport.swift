import Foundation
import Testing
import IterAstro
import IterConditions
import IterCosts
import IterModel
import IterPlan
import IterSky
import IterSources
import IterStore
@testable import IterFeatures

// SAMPLE-DATA section 6's Montana Loop as a library trip, for the tests of the day settings, the skipped stops and the cost basis: the
// fixture's five drives answered by a router that knows them by their end points, and any other pair by a straight line.

let montanaDenver = TimeZone(identifier: "America/Denver")!
let montanaPacific = TimeZone(identifier: "America/Los_Angeles")!
/// A clock six weeks before the trip: every drive is a typical one, none is asked again for traffic.
let montanaNow = Date(timeIntervalSince1970: 1_809_000_000)
let montanaFirstDay = LocalDay(year: 2027, month: 6, day: 12)

/// The fixture's drives by their places' names ("Great Falls>Logan Pass"): metres and seconds, from `CostsPreviewData.montana()`.
let montanaFixtureDrives: [String: (meters: Double, seconds: TimeInterval)] = [
    "Great Falls>Logan Pass": (281_635, 13_500), "Logan Pass>Lodge at Whitefish Lake": (93_986, 5_340),
    "Lodge at Whitefish Lake>Libby": (144_197, 5_820), "Libby>Sandpoint": (169_464, 7_260), "Sandpoint>Spokane": (117_321, 5_100),
]

/// Answers the fixture's drives and every other pair from the straight line (x 1.3 at 25 m/s, as `FakeRouting` does).
final class MontanaRouting: RoutingProvider, @unchecked Sendable {
    let descriptor = SourceCatalogue.appleDirections
    private let lock = NSLock()
    private var byEnds: [String: (meters: Double, seconds: TimeInterval)] = [:]
    private var asked = 0

    /// Teaches the router a drive by its end points.
    func know(_ from: Place, _ to: Place, meters: Double, seconds: TimeInterval) {
        lock.withLock { byEnds[Self.key(from.coordinate, to.coordinate)] = (meters, seconds) }
    }

    var requestCount: Int { lock.withLock { asked } }

    private static func key(_ a: Coordinate, _ b: Coordinate) -> String { "\(a.latitude),\(a.longitude)>\(b.latitude),\(b.longitude)" }

    func route(from: Coordinate, to: Coordinate, departing: Date?) async throws -> Route {
        let known = lock.withLock { () -> (meters: Double, seconds: TimeInterval)? in
            asked += 1
            return byEnds[Self.key(from, to)]
        }
        let meters = known?.meters ?? from.distance(to: to) * 1.3
        return Route(path: [from, to], seconds: known?.seconds ?? meters / 25, meters: meters, departing: departing,
                     isTrafficAware: departing != nil)
    }

    func eta(from: Coordinate, to: Coordinate, departing: Date) async throws -> ETA {
        let r = try await route(from: from, to: to, departing: departing)
        return ETA(seconds: r.seconds, arrival: departing.addingTimeInterval(r.seconds), departing: departing)
    }
}

/// The Montana Loop in an in-memory library: Great Falls as the start place, Saturday Logan Pass (a sight, 2 h) and the lodge, Sunday
/// Libby (15 min), Kootenai Falls (when asked for, 45 min), Sandpoint and Spokane (Pacific).
@MainActor
final class MontanaTrip {
    let library: LibraryStore
    let record: TripRecord
    let start: Place
    let routing = MontanaRouting()
    /// A router a test supplies in place of the fixture's (one that waits to be released, say); `model()` takes it when set.
    var routingOverride: (any RoutingProvider)?
    let sleeper = TestSleeper()
    let conditions = FakeConditions()
    /// Every place by name, the start included.
    private(set) var places: [String: Place] = [:]

    init(kootenai: Bool = false, dayCount: Int = 2) throws {
        library = LibraryStore(container: try IterStoreSchema.makeInMemoryContainer(), clock: { montanaNow })
        start = library.places.createUserSpot(name: "Great Falls", coordinate: Coordinate(latitude: 47.50024, longitude: -111.30081),
                                              timeZoneIdentifier: "America/Denver").value()
        places[start.name] = start
        record = library.trips.create(name: "Montana Loop", startDay: montanaFirstDay, dayCount: dayCount)
        library.trips.setStartPlace(record, to: start.id)
        add("Logan Pass", 48.69627, -113.71811, "America/Denver", day: 0, kind: .waypoint, dwell: 120)
        add("Lodge at Whitefish Lake", 48.41107, -114.33763, "America/Denver", day: 0, kind: .lodging, dwell: 0)
        add("Libby", 48.38829, -115.556, "America/Denver", day: 1, kind: .waypoint, dwell: 15)
        if kootenai { add("Kootenai Falls", 48.45556, -115.76472, "America/Denver", day: 1, kind: .waypoint, dwell: 45) }
        add("Sandpoint", 48.27659, -116.55325, "America/Los_Angeles", day: 1, kind: .waypoint, dwell: 0)
        add("Spokane", 47.65878, -117.42605, "America/Los_Angeles", day: 1, kind: .waypoint, dwell: 0)
        for (ends, drive) in montanaFixtureDrives {
            let names = ends.split(separator: ">").map(String.init)
            if let from = places[names[0]], let to = places[names[1]] { routing.know(from, to, meters: drive.meters, seconds: drive.seconds) }
        }
    }

    private func add(_ name: String, _ latitude: Double, _ longitude: Double, _ zone: String, day: Int, kind: StopKind, dwell: Int) {
        let place = library.places.createUserSpot(name: name, coordinate: Coordinate(latitude: latitude, longitude: longitude),
                                                  timeZoneIdentifier: zone).value()
        places[name] = place
        let stop = library.trips.addStop(place, to: record, day: day, session: .goldenMorning)
        library.trips.setKind(stop, to: kind)
        library.trips.setDwell(stop, minutes: dwell)
    }

    /// A stop's id by its place's name.
    func stopID(_ name: String) -> UUID {
        guard let id = library.trips.value(id: record.id)?.stops.first(where: { $0.place.name == name })?.id else {
            Issue.record("the trip has no stop \(name)")
            return UUID()
        }
        return id
    }

    private var made: [BuildModel] = []

    /// Every model made is closed when the test ends.
    isolated deinit { for model in made { model.close() } }

    func model(unit: DistanceUnit = .miles, legStore: (any PlannedLegStoring)? = nil) -> BuildModel {
        let sleeper = self.sleeper
        let model = BuildModel(tripID: record.id, library: library, conditions: conditions, packs: nil, routing: routingOverride ?? routing, now: { montanaNow },
                               engine: LightEngine(ephemeris: MemoizedEphemeris.shared), timing: BuildTiming(sleep: { try await sleeper.sleep($0) }),
                               legStore: legStore, distanceUnit: unit)
        made.append(model)
        return model
    }

    /// Opens the model and waits until every drive has been answered.
    func load(_ model: BuildModel) async -> Bool {
        model.open()
        return await settle { model.refreshIfChanged(); return !model.drivesPending }
    }
}

/// An instant as the timeline shows it: cut to the minute, 24-hour, in `zone`.
func shownTime(_ date: Date?, in zone: TimeZone) -> String {
    guard let date else { return "nil" }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = zone
    formatter.dateFormat = "HH:mm"
    return formatter.string(from: Date(timeIntervalSince1970: Double(Scheduler.shownMinute(date)) * 60))
}

extension BuildModel {
    /// The drive into the stop of this place, from the rows.
    func drive(into name: String) -> BuildDrive? {
        guard let id = trip?.stops.first(where: { $0.place.name == name })?.id else { return nil }
        return rows.compactMap(\.drive).first { $0.toStopID == id }
    }
    func dayHeaders() -> [BuildDayHeader] { rows.compactMap { if case .dayHeader(let h) = $0.kind { h } else { nil } } }
}
