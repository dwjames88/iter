import Foundation
import IterCosts
import IterModel
import IterPlan
import IterSky
import IterStore

/// The Montana sample of SAMPLE-DATA section 6, as the cost models take it. `trip`, `layout` and the names give `basis`; `seed` is what
/// the store holds (case A: no trip field, no typed price); `schedule` is the facts the scheduler will supply. The layout is scheduled
/// with the trip's own day settings (`TripCostFields.daySettings`; untouched, 8:00 AM and 8 hours), so its times are the facts' times.
public struct MontanaCosts: Sendable {
    public let trip: Trip
    public let layout: TripDayLayout
    /// Where the five drives leave from: Great Falls, Logan Pass, the lodge, Libby, Sandpoint.
    public let legStarts: [Coordinate?]
    public let stopNames: [UUID: String]
    public let startName: String
    /// Logan Pass, Lodge at Whitefish Lake, Libby, Sandpoint, Spokane.
    public let stopIDs: [UUID]
    public let driving: DrivingMinutes
    public let schedule: [DayScheduleFacts]
    public let seed: CostsSeed
    /// EIA Rocky Mountain, regular, $3.098, week of Mon, Jun 7, 2027, published Tue, Jun 8: seeded, not a figure EIA published.
    public let seededAverage: RegionalAverage
    public let now: Date
    /// When the sample's typed prices were entered: Fri, Jun 11, 2027, 6:00 AM MDT, "entered Jun 11".
    public let typedAt: Date

    /// Nothing loading.
    public var basis: TripCostBasis {
        TripCostBasis(trip: trip, layout: layout, legStarts: legStarts, pending: [], driving: driving, stopNames: stopNames, startName: startName)
    }
}

/// The sample trip's cost state: Canyon Country with no vehicle and no price, two unpriced 1-night stays (Page on day 0, Moab on
/// day 1) and none on days 2 and 3: "4 · 3 nights", "2 nights · 2 unpriced", Thursday "No place to stay". The store is empty.
public struct CanyonCountryCosts: Sendable {
    public let basis: TripCostBasis
    /// Thursday, the day frames 06, 10 and 11 show (SAMPLE-DATA section 4).
    public let thursday: DayScheduleFacts
    /// The sample's clock: Mon, Dec 7, 2026, 6:20 PM MST.
    public let now: Date
}

/// Cost samples for tests, previews and the rig, made of values only: IterPlan's `Scheduler` and `TripDayLayout` on fixed trips, as
/// `Tests/IterCostsTests/Costs/MontanaTrip.swift` does (it cannot be imported from a test bundle). No store, no clock, no network.
public enum CostsPreviewData {
    /// The Montana sample's clock: Sat, Jun 12, 2027, 7:30 AM MDT, the trip's first day.
    public static let montanaNow = Date(timeIntervalSince1970: 1_812_807_000)

    /// The Montana Loop with the fixture's metres and seconds, routed (not estimated). Kootenai Falls, skipped, is not a stop until the
    /// scheduler bridges skipped stops; the schedule's facts still count it ("1 skipped").
    public static func montana(now: Date = montanaNow) -> MontanaCosts {
        let start = place("Great Falls", 47.50024, -111.30081, "America/Denver")
        let stops = [
            Stop(place: place("Logan Pass", 48.69627, -113.71811, "America/Denver"), dayIndex: 0, session: .goldenMorning, dwellMinutes: 120,
                 kind: .waypoint),
            Stop(place: place("Lodge at Whitefish Lake", 48.41107, -114.33763, "America/Denver"), dayIndex: 0, session: .goldenMorning,
                 kind: .lodging),
            Stop(place: place("Libby", 48.38829, -115.556, "America/Denver"), dayIndex: 1, session: .goldenMorning, dwellMinutes: 15,
                 kind: .waypoint),
            Stop(place: place("Sandpoint", 48.27659, -116.55325, "America/Los_Angeles"), dayIndex: 1, session: .goldenMorning, kind: .waypoint),
            Stop(place: place("Spokane", 47.65878, -117.42605, "America/Los_Angeles"), dayIndex: 1, session: .goldenMorning, kind: .waypoint),
        ]
        let trip = Trip(name: "Montana Loop", startDay: LocalDay(year: 2027, month: 6, day: 12), dayCount: 2, stops: stops,
                        startPlaceID: start.id)
        let places = [start] + stops.map(\.place), ids = [start.id] + stops.map(\.id)
        let meters: [Double] = [281_635, 93_986, 144_197, 169_464, 117_321], seconds: [Double] = [13_500, 5_340, 5_820, 7_260, 5_100]
        var legs: [LegKey: Leg] = [:]
        for index in stops.indices {
            legs[LegKey(ids[index], ids[index + 1])] = Leg(from: places[index].coordinate, to: places[index + 1].coordinate,
                                                           seconds: seconds[index], meters: meters[index], isEstimate: false)
        }
        // As the app schedules it: the trip's own day settings, which for this trip (no trip field) are the untouched trip's.
        let schedule = Scheduler().schedule(trip: trip, start: start, windows: [:], legs: legs,
                                            days: TripCostFields.empty.daySettings(dayCount: trip.dayCount))
        let typedAt = Date(timeIntervalSince1970: 1_812_715_200)
        // EPA's record 45724, as `EPAEntry.vehicle()` makes it: its model is "Camry LE/SE" ("Camry" alone is the V6, 45719).
        let camry = Vehicle(name: "2023 Toyota Camry LE/SE", year: 2023, make: "Toyota", model: "Camry LE/SE",
                            trim: "2.5 L, 4 cyl, Automatic (S8), FWD, 3-mode (Spt/Normal/Eco)", kind: .gas, fuelGrade: .regular,
                            cityMPG: 28, highwayMPG: 39, combinedMPG: 32, epaID: 45724)
        let mountain = stops[0].place.timeZone, pacific = stops[4].place.timeZone
        return MontanaCosts(
            trip: trip,
            layout: TripDayLayout.make(trip: trip, start: start, schedule: schedule, lights: [:], suggestions: []),
            legStarts: places.dropLast().map { $0.coordinate },
            stopNames: Dictionary(uniqueKeysWithValues: stops.map { ($0.id, $0.place.name) }),
            startName: start.name,
            stopIDs: stops.map(\.id),
            driving: DrivingMinutes(perLeg: [225, 89, 97, 121, 85], perDay: [314, 303], trip: 617),
            schedule: [
                DayScheduleFacts(dayIndex: 0, date: trip.day(0), routeFrom: start.name, routeTo: stops[1].place.name,
                                 leave: Date(timeIntervalSince1970: 1_812_808_800), leaveZone: mountain,
                                 arrive: Date(timeIntervalSince1970: 1_812_834_840), arriveZone: mountain, arriveIsAbout: true,
                                 stops: 2, skipped: 0, flags: []),
                DayScheduleFacts(dayIndex: 1, date: trip.day(1), routeFrom: stops[1].place.name, routeTo: stops[4].place.name,
                                 leave: Date(timeIntervalSince1970: 1_812_895_200), leaveZone: mountain,
                                 arrive: Date(timeIntervalSince1970: 1_812_914_280), arriveZone: pacific, arriveIsAbout: true,
                                 stops: 3, skipped: 1, flags: []),
            ],
            seed: CostsSeed(
                stops: [stops[0].id: StopCostFields(role: .sight),
                        stops[1].id: StopCostFields(role: .lodging, stayNights: 1, stayTotalCents: 18_900, stayConfirmation: "WF-2231"),
                        stops[2].id: StopCostFields(role: .fuel),
                        stops[3].id: StopCostFields(role: .waypoint),
                        stops[4].id: StopCostFields(role: .rest)],
                vehicles: [GarageVehicle(vehicle: camry, isDefault: true, createdAt: typedAt, updatedAt: typedAt)]),
            seededAverage: RegionalAverage(area: .padd4, grade: .regular, priceMilli: 3098, week: Date(timeIntervalSince1970: 1_812_326_400),
                                           published: Date(timeIntervalSince1970: 1_812_412_800)),
            now: now,
            typedAt: typedAt)
    }

    /// Canyon Country as the app's sample mode plans it (SAMPLE-DATA section 4, `BuildSampleTripTests`): `SampleLibrary.seed` into an
    /// in-memory library at the sample's clock, its light windows from the light engine, every drive the scheduler's straight-line
    /// estimate. Nine stops on Dec 8 to 11, 2026, no start place: 432.7 mi, and 595 min of driving as the timeline shows it. Scheduled
    /// with the trip's own day settings, the untouched trip's (its store is empty): 8:00 AM and 8 hours.
    @MainActor public static func canyonCountryCosts() -> CanyonCountryCosts {
        let now = Date(timeIntervalSince1970: 1_796_692_800)
        let library: LibraryStore
        do {
            library = LibraryStore(container: try IterStoreSchema.makeInMemoryContainer(), clock: { now })
        } catch {
            preconditionFailure("The in-memory preview store did not open: \(error)")
        }
        guard let trip = library.trips.value(id: SampleLibrary.seed(into: library, now: now).canyonCountryID) else {
            preconditionFailure("The sample library has no Canyon Country")
        }
        let windows = Scheduler().sessionWindows(for: trip, engine: LightEngine(ephemeris: MemoizedEphemeris.shared))
        let schedule = Scheduler().schedule(trip: trip, start: nil, windows: windows, legs: [:],
                                            days: TripCostFields.empty.daySettings(dayCount: trip.dayCount))
        let layout = TripDayLayout.make(trip: trip, start: nil, schedule: schedule, lights: [:], suggestions: [])
        let moab = TimeZone(identifier: "America/Denver")
        return CanyonCountryCosts(
            basis: TripCostBasis(trip: trip, layout: layout, legStarts: TripCostInputs.drives(layout).map { $0.leg?.from }, pending: [],
                                 driving: DrivingMinutes(perLeg: [7, 133, 188, 22, 38, 57, 126, 24], perDay: [7, 343, 95, 150], trip: 595),
                                 stopNames: Dictionary(uniqueKeysWithValues: trip.stops.map { ($0.id, $0.place.name) }), startName: nil),
            thursday: DayScheduleFacts(dayIndex: 2, date: trip.day(2), routeFrom: "Lodging in Moab", routeTo: "Delicate Arch",
                                       leave: Date(timeIntervalSince1970: 1_796_908_080), leaveZone: moab,
                                       arrive: Date(timeIntervalSince1970: 1_796_939_640), arriveZone: moab, arriveIsAbout: false,
                                       stops: 2, skipped: 0, flags: []),
            now: now)
    }

    private static func place(_ name: String, _ latitude: Double, _ longitude: Double, _ zone: String) -> Place {
        Place(name: name, coordinate: Coordinate(latitude: latitude, longitude: longitude), timeZoneIdentifier: zone, category: .landscape,
              origin: .user)
    }
}
