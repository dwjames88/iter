import Foundation
import IterModel
import IterPlan
import IterCosts

/// The Montana sample (PLAN 2.8.3; the meters and seconds are the web fixture's, `Fixtures/montana.json`) as an Iter trip, scheduled by
/// IterPlan's own `Scheduler` and laid out by its own `TripDayLayout`: Great Falls as the start place, Logan Pass and Whitefish (the
/// lodging) on day 1, Libby, Sandpoint and Spokane on day 2. Kootenai Falls, skipped on the web, is left out, as a skipped stop will be
/// bridged. The stops that are not lodging are waypoints, the only other kind the model has.
struct MontanaTrip {
    static let meters: [Double] = [281_635, 93_986, 144_197, 169_464, 117_321]
    static let seconds: [Double] = [13_500, 5_340, 5_820, 7_260, 5_100]
    /// The sample's clock: Sat Jun 12 2027, 7:30 AM MDT.
    static let now = Date(timeIntervalSince1970: 1_812_807_000)
    /// The Monday of the seeded regional average: 5.6 days before `now`. Typed prices are dated the day before, inside the sample's time.
    static let week = Date(timeIntervalSince1970: 1_812_326_400)
    static let typedAt = Date(timeIntervalSince1970: 1_812_715_200)
    static let denver = TimeZone(identifier: "America/Denver")!

    let start: Place
    let trip: Trip
    let layout: TripDayLayout

    /// - `routed`: the legs (0 to 4) that have a route; the scheduler estimates the others.
    /// - `meters`: a leg's meters instead of the fixture's.
    /// - `unscheduled`: stops (0 to 4) the schedule has no entry for, so the drive into them has no leg. Not stop 0, which then has no drive.
    /// - `first`, `overnight`, `libby`: the kinds of Logan Pass, Whitefish and Libby (the lodging is some of them, or none).
    /// - `stopCount`: how many of the five stops the trip has (the first ones).
    /// - `transfer`: how the drive into day 2 is timed.
    /// - `startPlace`: false is a trip with no start place, so Logan Pass has no drive in.
    init(dayCount: Int = 2, routed: Set<Int> = [0, 1, 2, 3, 4], meters: [Int: Double] = [:], unscheduled: Set<Int> = [],
         first: StopKind = .waypoint, overnight: StopKind = .lodging, libby: StopKind = .waypoint, stopCount: Int = 5,
         transfer: TransferTiming? = nil, startPlace: Bool = true) {
        func place(_ name: String, _ latitude: Double, _ longitude: Double, _ zone: String) -> Place {
            Place(name: name, coordinate: Coordinate(latitude: latitude, longitude: longitude), timeZoneIdentifier: zone, category: .landscape, origin: .user)
        }
        let start = place("Great Falls", 47.50024, -111.30081, "America/Denver")
        let everyStop = [
            Stop(place: place("Logan Pass", 48.69627, -113.71811, "America/Denver"), dayIndex: 0, session: .goldenMorning, dwellMinutes: 120, kind: first),
            Stop(place: place("Whitefish", 48.41107, -114.33763, "America/Denver"), dayIndex: 0, session: .goldenMorning, kind: overnight),
            Stop(place: place("Libby", 48.38829, -115.556, "America/Denver"), dayIndex: 1, session: .goldenMorning, dwellMinutes: 15, kind: libby),
            Stop(place: place("Sandpoint", 48.27659, -116.55325, "America/Los_Angeles"), dayIndex: 1, session: .goldenMorning, kind: .waypoint),
            Stop(place: place("Spokane", 47.65878, -117.42605, "America/Los_Angeles"), dayIndex: 1, session: .goldenMorning, kind: .waypoint),
        ]
        let stops = Array(everyStop.prefix(stopCount))
        let trip = Trip(name: "Montana loop", startDay: LocalDay(year: 2027, month: 6, day: 12), dayCount: dayCount, stops: stops,
                        transferTimings: transfer.map { [1: $0] } ?? [:], startPlaceID: startPlace ? start.id : nil)
        let ids = [start.id] + stops.map(\.id), places = [start] + stops.map(\.place)
        var legs: [LegKey: Leg] = [:]
        for index in routed where index < stops.count {
            legs[LegKey(ids[index], ids[index + 1])] = Leg(from: places[index].coordinate, to: places[index + 1].coordinate,
                                                           seconds: Self.seconds[index], meters: meters[index] ?? Self.meters[index], isEstimate: false)
        }
        let origin = startPlace ? start : nil
        let full = Scheduler().schedule(trip: trip, start: origin, windows: [:], legs: legs)
        let hidden = Set(unscheduled.map { stops[$0].id })
        let schedule = TripSchedule(stops: full.stops.filter { !hidden.contains($0.stopID) })
        self.start = start
        self.trip = trip
        self.layout = TripDayLayout.make(trip: trip, start: origin, schedule: schedule, lights: [:], suggestions: [])
    }

    var stops: [Stop] { trip.stops }
    var logan: Stop { trip.stops[0] }
    var whitefish: Stop { trip.stops[1] }
    var libby: Stop { trip.stops[2] }
    var sandpoint: Stop { trip.stops[3] }
    var drives: [TripDriveItem] { TripCostInputs.drives(layout) }

    /// The state each drive leaves from: the drives leave Great Falls, Logan Pass, Whitefish, Libby and Sandpoint, in Montana and Idaho; with no
    /// start place the first of them is gone.
    var legStates: [String?] { Array(["MT", "MT", "MT", "MT", "ID"].suffix(drives.count)) }

    /// The adapter: all of 3.2 in one value, prices resolved for `vehicle` inside it. The stay is at Whitefish (`stayAt` another stop's index) for
    /// one night at $189.00 unless `nights` and `stay` say otherwise.
    func inputs(vehicle: Vehicle? = camry, stopPrices: [StopPrice] = [], tripPrice: (milli: Int, grade: Vehicle.FuelGrade?, setAt: Date)? = nil,
                averages: [RegionalAverage] = [], isFetching: Bool = false, now: Date = MontanaTrip.now, pending: Set<UUID> = [],
                stayAt: Int = 1, nights: Int = 1, stay: Int? = 18_900, mpgBasis: FuelSettings.MPGBasis = .combined) -> TripCostInputs {
        let lodging = trip.stops.indices.contains(stayAt) ? trip.stops[stayAt].id : whitefish.id
        return TripCostInputs(layout: layout, trip: trip, vehicle: vehicle, mpgBasis: mpgBasis, legStates: legStates, stopPrices: stopPrices,
                              tripPrice: tripPrice, averages: averages, isFetching: isFetching, now: now, pending: pending,
                              nights: [lodging: nights], cents: stay.map { [lodging: $0] } ?? [:])
    }

    /// The resolver's prices on this trip, in the order of `drives`.
    func prices(vehicle: Vehicle? = camry, stopPrices: [StopPrice] = [], tripPrice: (milli: Int, grade: Vehicle.FuelGrade?, setAt: Date)? = nil,
                averages: [RegionalAverage] = [], isFetching: Bool = false, now: Date = MontanaTrip.now) -> [LegPrice] {
        inputs(vehicle: vehicle, stopPrices: stopPrices, tripPrice: tripPrice, averages: averages, isFetching: isFetching, now: now).prices
    }

    /// The arithmetic on `inputs`.
    func summary(vehicle: Vehicle? = camry, stopPrices: [StopPrice] = [], tripPrice: (milli: Int, grade: Vehicle.FuelGrade?, setAt: Date)? = nil,
                 averages: [RegionalAverage] = [], pending: Set<UUID> = [], nights: Int = 1, stay: Int? = 18_900) -> TripCostSummary {
        inputs(vehicle: vehicle, stopPrices: stopPrices, tripPrice: tripPrice, averages: averages, pending: pending, nights: nights, stay: stay).summary
    }
}

/// Rocky Mountain, regular, $3.098, the week of Monday 2027-06-07: the sample's seeded average (not one EIA published).
let rockyMountain3098 = RegionalAverage(area: .padd4, grade: .regular, priceMilli: 3098, week: MontanaTrip.week)

/// The trip's own price, typed on the day before the sample's clock.
func tripPrice(_ milli: Int, grade: Vehicle.FuelGrade? = nil) -> (milli: Int, grade: Vehicle.FuelGrade?, setAt: Date) {
    (milli, grade, MontanaTrip.typedAt)
}
