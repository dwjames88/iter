import Foundation
import IterModel
import IterPlan
@testable import IterTripAI

// Fixtures for the corridor core's tests. Every expected figure in these suites was worked independently in Python (python3 -I),
// from the formulas as specified, not from this code.

func c(_ latitude: Double, _ longitude: Double) -> Coordinate { Coordinate(latitude: latitude, longitude: longitude) }

/// Metres per degree of latitude in the corridor's plane (6,371,000·π/180).
let mpd = 6_371_000.0 * .pi / 180

/// The point `fraction` of the way from `a` to `b`, then `meters` to the left of the drive, built in the segment's own frame (the
/// frame `PolylineProjection` measures it in), so its cross-track distance is `meters` and its fraction along is `fraction`.
func offset(from a: Coordinate, to b: Coordinate, fraction: Double, meters: Double) -> Coordinate {
    let cosLat = cos((a.latitude + b.latitude) / 2 * .pi / 180)
    let x = (b.longitude - a.longitude) * .pi / 180 * cosLat * 6_371_000
    let y = (b.latitude - a.latitude) * .pi / 180 * 6_371_000
    let length = (x * x + y * y).squareRoot()
    let px = fraction * x - meters * y / length, py = fraction * y + meters * x / length
    return c(a.latitude + py / mpd, a.longitude + px / (mpd * cosLat))
}

/// `meters` due north of `point` on the haversine sphere `Coordinate.distance` uses.
func north(of point: Coordinate, meters: Double) -> Coordinate {
    c(point.latitude + meters / (Coordinate.earthRadiusMeters * .pi / 180), point.longitude)
}

/// A routed drive with a straight road line.
func drive(_ a: Coordinate, _ b: Coordinate, seconds: Double, meters: Double, estimate: Bool = false) -> Leg {
    Leg(from: a, to: b, seconds: seconds, meters: meters, isEstimate: estimate, path: [a, b])
}

/// One drive of a line, by hand.
func routeLeg(_ a: Coordinate, _ b: Coordinate, from: String = "A", to: String = "B", day: Int = 0, seconds: Double = 3_600,
              meters: Double? = nil, estimate: Bool = false) -> RouteLeg {
    let leg = drive(a, b, seconds: seconds, meters: meters ?? PlaneLine.length(of: [a, b]), estimate: estimate)
    return RouteLeg(key: LegKey(UUID(), UUID()), dayIndex: day, drivenOnDay: day, fromStart: false, fromName: from, toName: to, from: a,
                    to: b, leg: leg)
}

/// A straight line due north from 45° N, 110° W, `meters` long in the plane, as one drive.
func northLine(meters: Double, day: Int = 0) -> RouteLine {
    let a = c(45, -110)
    return RouteLine(legs: [routeLeg(a, c(45 + meters / mpd, -110), day: day, meters: meters)])
}

func candidate(_ name: String, _ at: Coordinate, id: String? = nil, placeID: String? = nil, saved: UUID? = nil,
               kinds: [AlongKind] = [.fuel], sources: [AlongSource] = [.appleMaps]) -> AlongCandidate {
    AlongCandidate(id: id ?? name, name: name, coordinate: at, placeID: placeID, savedPlaceID: saved, kinds: kinds, sources: sources)
}

func place(_ name: String, _ at: Coordinate, zone: String = "America/Denver", externalID: String? = nil) -> Place {
    Place(externalID: externalID, name: name, coordinate: at, timeZoneIdentifier: zone, category: .landscape, origin: .user)
}

func waypoint(_ name: String, day: Int, _ at: Coordinate, dwell: Int = 0, kind: StopKind = .waypoint, zone: String = "America/Denver",
              externalID: String? = nil) -> Stop {
    Stop(place: place(name, at, zone: zone, externalID: externalID), dayIndex: day, session: .goldenMorning, dwellMinutes: dwell, kind: kind)
}

/// Montana's road trip with the cost fixture's drives (`CostsPreviewData.montana`, `IterFeatures/Costs/CostsPreviewData.swift:67`):
/// its coordinates, its seconds and metres, routed, and the day starting at 8:00 AM, as `SchedulerDayStartTests` times it (Spokane
/// at 12:18:00 PM PDT). Libby to Sandpoint is 7,260 s and 169,464 m. The fixture stores no road line; with `roadLine` (the
/// default) each drive carries an INVENTED one, the straight segment between its stops, so the split knows where the road is.
/// `roadLine: false` is the fixture exactly, a routed figure whose road is not known. `libbyToSandpointSeconds` is changed by ONE
/// test only, which says so and calls its drive invented.
struct Montana {
    static let saturday = LocalDay(year: 2027, month: 6, day: 12)
    static let eightAM = LocalTime(hour: 8, minute: 0)

    let greatFalls = place("Great Falls", c(47.50024, -111.30081))
    let loganPass = waypoint("Logan Pass", day: 0, c(48.69627, -113.71811), dwell: 120)
    let whitefish = waypoint("Whitefish", day: 0, c(48.41107, -114.33763), kind: .lodging)
    let libby = waypoint("Libby", day: 1, c(48.38829, -115.556), dwell: 15, externalID: "I-libby")
    let sandpoint = waypoint("Sandpoint", day: 1, c(48.27659, -116.55325), zone: "America/Los_Angeles")
    let spokane = waypoint("Spokane", day: 1, c(47.65878, -117.42605), zone: "America/Los_Angeles")
    var libbyToSandpointSeconds: Double = 7_260
    var roadLine = true

    var trip: Trip {
        Trip(name: "Montana loop", startDay: Montana.saturday, dayCount: 2, stops: [loganPass, whitefish, libby, sandpoint, spokane],
             startPlaceID: greatFalls.id)
    }

    var legs: [LegKey: Leg] {
        func fixture(_ a: Coordinate, _ b: Coordinate, _ seconds: Double, _ meters: Double) -> Leg {
            Leg(from: a, to: b, seconds: seconds, meters: meters, isEstimate: false, path: roadLine ? [a, b] : [])
        }
        return [LegKey(greatFalls.id, loganPass.id): fixture(greatFalls.coordinate, loganPass.place.coordinate, 13_500, 281_635),
                LegKey(loganPass.id, whitefish.id): fixture(loganPass.place.coordinate, whitefish.place.coordinate, 5_340, 93_986),
                LegKey(whitefish.id, libby.id): fixture(whitefish.place.coordinate, libby.place.coordinate, 5_820, 144_197),
                LegKey(libby.id, sandpoint.id): fixture(libby.place.coordinate, sandpoint.place.coordinate, libbyToSandpointSeconds, 169_464),
                LegKey(sandpoint.id, spokane.id): fixture(sandpoint.place.coordinate, spokane.place.coordinate, 5_100, 117_321)]
    }

    func settings(limit: Int? = nil, latest: LocalTime? = nil) -> DaySettings {
        DaySettings(start: Montana.eightAM, drivingLimitMinutes: limit, latestArrival: latest)
    }

    func schedule(_ days: DaySettings? = nil) -> TripSchedule {
        Scheduler().schedule(trip: trip, start: greatFalls, windows: [:], legs: legs, days: days ?? settings())
    }

    func layout() -> TripDayLayout {
        TripDayLayout.make(trip: trip, start: greatFalls, schedule: schedule(), lights: [:], suggestions: [])
    }

    func line(days: ClosedRange<Int>? = nil) -> RouteLine { RouteLine.make(layout: layout(), days: days) }
}

/// An instant given in epoch seconds, as `SchedulerDayStartTests` gives its vectors.
func epoch(_ seconds: Int) -> Date { Date(timeIntervalSince1970: TimeInterval(seconds)) }
