import Foundation
import IterModel
import IterPlan

/// Everything `TripCosts.compute` takes, made together from IterPlan's day layout and IterModel's trip (PLAN 3.2), so that the legs, their
/// prices and the fuel settings always agree, and so do the prices and the vehicle: the prices are resolved here, for the vehicle held here.
/// It reads no store and no global: what the model does not hold yet (nights, a stay's price, typed prices, the vehicle) comes in by stop id.
/// A drive's distance is Apple Maps data, so it only passes through in memory: nothing here is `Codable`.
public struct TripCostInputs: Hashable, Sendable {
    /// What a stay has beyond the trip's last day's night: no day holds it and no total counts it ("2 of 3 nights in this trip").
    public struct Outside: Hashable, Sendable {
        public let nights: Int
        /// The priced nights' share of the stay's total; nil for a stay with no price.
        public let cents: Int?
    }

    /// One stay as the lodging arithmetic counts it (DESIGN 2.5 Nights), so a screen that names a stay's nights or money reads the
    /// figures the Day panes add up and works out none of its own.
    public struct StayNights: Hashable, Sendable {
        /// The day index of its first night: the stop's own day, or the day the drive into it is driven on (`drivenOnDay`), whichever is
        /// earlier. After an evening-before drive that is the day of the stop the drive leaves from, two or more days before the stay's own
        /// when days without stops lie between (`TripDays`).
        public let firstNight: Int
        /// All its nights as counted: the figure given within 1...10,000, else 1 (no figure is one night).
        public let nights: Int
        /// Its nights inside the trip, from `firstNight` up to the trip's last day's night; 0 for a stay that starts past it.
        public let inTrip: Int
        /// The shares of its total for the nights inside the trip, the Day panes' figures summed; nil when it has no usable total.
        public let cents: Int?
    }

    public let dayCount: Int
    /// The Days pair's nights (DESIGN 2.5): the days less one, and one more when a stay covers the last day's night.
    public let calendarNights: Int
    /// The nights with a stay: a night two stays share counts once. The Lodging caption's first figure ("2 nights · 2 unpriced");
    /// `summary.totals.nights` counts a shared night once per stay.
    public let nightsWithAStay: Int
    /// The caption's second figure, in the same unit: the nights with a stay that a stay covering them leaves unpriced, a
    /// shared night once, so never more than `nightsWithAStay`. `summary.totals.unpricedNights` is the web planner's count, per stay.
    public let unpricedNightsWithAStay: Int
    /// The days whose night has no stay, for "No place to stay": only days before the last, since ending a trip at home is the normal case.
    public let daysWithoutStay: [Int]
    public let legs: [CostLeg]
    /// The stop each leg arrives at (`TripDriveItem.toStopID`), in the order of `legs`: where a Fuel stop ends a stretch (`fuelRange`).
    public let legEnds: [UUID]
    /// For each leg, in the order of `legs`: nil for a measured drive (routed, not loading); for any other (an estimate, or a drive still
    /// loading) the least its road can be, in whole metres: its straight line scaled to hold anywhere on Earth (`leastRoadMeters`), or 0 with
    /// no leg yet. The fuel range check's lower bound (`FuelRange.Length.atLeast`).
    public let straightLines: [Int?]
    /// `FuelPriceResolver.resolve`'s, one per drive, for the vehicle held here: the texts read them (`CostsText.gasPrice`, `driveFuel`).
    public let prices: [LegPrice]
    public let lodging: [LodgingCost]
    public let vehicle: Vehicle?
    public let fuel: FuelSettings
    /// By the stay's stop id, only for stays with nights past the trip's last day's night.
    public let outside: [UUID: Outside]
    /// By the stay's stop id, every stay (`stop.kind == .lodging`) and nothing else.
    public let stays: [UUID: StayNights]
    /// The trip's stop ids in the scheduler's order (`Scheduler.ordered`): by day, then by place in the array (R13-10).
    /// The one order every reader of "earlier" or "later" in the trip uses: the fuel-price resolver here, and Go's and Home's "the later
    /// stay" on a shared night. The stored array is never trusted for it.
    public let stopOrder: [UUID]

    public var summary: TripCostSummary { TripCosts.compute(dayCount: dayCount, legs: legs, lodging: lodging, vehicle: vehicle, fuel: fuel) }

    /// The layout's drives in trip order: the order of `legs`, of `prices`, and of `TripCostSummary.legs`.
    public static func drives(_ layout: TripDayLayout) -> [TripDriveItem] {
        layout.groups.flatMap(\.items).compactMap { item -> TripDriveItem? in
            switch item {
            case .driveIn(let drive), .drive(let drive): drive
            case .stop, .addStop: nil
            }
        }
    }

    /// How many of the legs of a day (or of the trip, with no day) have a fuel cost, and how many there are: "2 of 3 legs priced".
    public func legsPriced(onDay day: Int? = nil) -> (priced: Int, of: Int) {
        let costs = summary.legs, own = legs.indices.filter { day == nil || legs[$0].dayIndex == day }
        return (priced: own.filter { costs[$0].fuelCents != nil }.count, of: own.count)
    }

    /// - `legStates`: the two-letter US state of the place each drive leaves from, nil outside the US (`FuelPriceResolver.resolve`).
    /// - `stopPrices`, `tripPrice`, `averages`, `isFetching`, `now`: the resolver's, for `vehicle`. A gas leg carries its resolved price and the
    ///   settings none, so a price the resolver passed over (another grade) cannot stand in. The core charges an electric vehicle at the
    ///   settings' electricity price and ignores a leg's own (a leg's price is a gas price), so there the legs carry none and the settings carry
    ///   the legs' price.
    /// - `pending`: stops whose incoming drive is still loading: no result.
    /// - `nights`, `cents`: by lodging stop id until the store has them; no nights is one night, no cents is unpriced. A stay's total is
    ///   split over its nights (DESIGN 2.5): each night is its own entry on its own day, the remainder one cent each to the earliest nights, and
    ///   the shares of a stay wholly inside the trip sum to its total. A night belongs to the day whose drive ended at the lodging
    ///   (`drivenOnDay`, which for an evening-before drive is the day before the stop's). Every day has a night, the last included.
    public init(layout: TripDayLayout, trip: Trip, vehicle: Vehicle?, mpgBasis: FuelSettings.MPGBasis = .combined, legStates: [String?],
                stopPrices: [StopPrice] = [], tripPrice: (milli: Int, grade: Vehicle.FuelGrade?, setAt: Date)? = nil, averages: [RegionalAverage] = [],
                isFetching: Bool = false, now: Date, pending: Set<UUID> = [], nights: [UUID: Int] = [:], cents: [UUID: Int] = [:]) {
        let drives = Self.drives(layout)
        let electric = vehicle?.kind == .electric
        // The scheduler's order (`Scheduler.ordered`, which is internal to IterPlan): by day, then by place in the array, so a stop moved
        // to an earlier day comes before the later days' stops wherever it sits, and a later Fuel stop cannot price an earlier leg.
        let stopOrder = trip.stops.enumerated().sorted { ($0.element.dayIndex, $0.offset) < ($1.element.dayIndex, $1.offset) }.map(\.element.id)
        self.stopOrder = stopOrder
        let prices = FuelPriceResolver.resolve(legEnds: drives.map(\.toStopID), legStates: legStates, stopOrder: stopOrder, stopPrices: stopPrices,
                                               tripPrice: tripPrice, averages: averages, isFetching: isFetching, vehicle: vehicle, now: now)
        dayCount = trip.dayCount
        self.vehicle = vehicle
        self.prices = prices
        legs = drives.enumerated().map { index, drive in
            CostLeg(dayIndex: drive.drivenOnDay, meters: drive.leg?.meters ?? 0, priceMilli: electric ? nil : prices[index].priceMilli,
                    hasResult: drive.leg != nil && !pending.contains(drive.toStopID))
        }
        legEnds = drives.map(\.toStopID)
        straightLines = drives.map { drive in
            guard let leg = drive.leg else { return 0 }
            return leg.isEstimate || pending.contains(drive.toStopID) ? Self.leastRoadMeters(from: leg.from, to: leg.to) : nil
        }
        // A trip with no drive costs nothing whatever the price. The core says 0 for a trip with no legs only when it has a price (it mirrors the
        // web planner, which needs one), so the settings carry a price of 0, which prices no leg since there is none. A drive still loading or
        // with no route is a leg with no result, and stays unknown.
        let free = drives.isEmpty ? 0 : nil
        fuel = FuelSettings(mpgBasis: mpgBasis, gasPriceMilli: electric ? nil : free,
                            electricityPriceMilli: electric ? free ?? prices.compactMap(\.priceMilli).first : nil)

        let drivenOn = Dictionary(drives.map { ($0.toStopID, $0.drivenOnDay) }, uniquingKeysWith: { first, _ in first })
        var entries: [LodgingCost] = [], beyond: [UUID: Outside] = [:], counted: [UUID: StayNights] = [:]
        for stop in trip.stops where stop.kind == .lodging {
            let count = min(max(nights[stop.id] ?? 1, 1), maxNights), first = min(stop.dayIndex, drivenOn[stop.id] ?? stop.dayIndex)
            let total = cents[stop.id].flatMap { (0...maxCents).contains($0) ? $0 : nil }
            let shares = (0..<count).map { night in total.map { $0 / count + (night < $0 % count ? 1 : 0) } }
            let inside = max(0, min(count, trip.dayCount - first))
            for (night, share) in shares.enumerated().prefix(inside) { entries.append(LodgingCost(dayIndex: first + night, nights: 1, cents: share)) }
            if inside < count {
                beyond[stop.id] = Outside(nights: count - inside, cents: total == nil ? nil : shares.dropFirst(inside).reduce(0) { $0 + ($1 ?? 0) })
            }
            counted[stop.id] = StayNights(firstNight: first, nights: count, inTrip: inside,
                                          cents: total == nil ? nil : shares.prefix(inside).reduce(0) { $0 + ($1 ?? 0) })
        }
        lodging = entries
        outside = beyond
        stays = counted
        let slept = Set(entries.map(\.dayIndex))
        nightsWithAStay = slept.count
        unpricedNightsWithAStay = Set(entries.filter { $0.cents == nil }.map(\.dayIndex)).count
        calendarNights = max(trip.dayCount - 1, 0) + (slept.contains(trip.dayCount - 1) ? 1 : 0)
        daysWithoutStay = (0..<max(trip.dayCount - 1, 0)).filter { !slept.contains($0) }
    }
}
