import Foundation
import IterModel

/// The fuel range check of a trip (DESIGN 6.7, R12-1): with a full tank or charge when the trip starts and at each stop that refills the
/// vehicle, is any stretch between them longer than the vehicle goes? Integer arithmetic on the legs as they show; it flags, and moves nothing.
public enum FuelRangeCheck: Hashable, Sendable {
    /// Nothing is checked and nothing shows: no reserve is set (`reserve(stored:)` nil), or the trip has no vehicle.
    case off
    /// A gas, diesel, hybrid or plug-in hybrid vehicle with no usable tank size: no check, and the row says it needs one.
    case needsTankSize
    /// An electric vehicle with no usable range figure: no check, and the row says it needs one.
    case needsRange
    /// The vehicle has no figure for the trip's economy basis (a vehicle saved with no highway figure, on Highway): no check, and the row
    /// says it needs the vehicle's economy.
    case needsEconomy
    /// The trip is on Custom with no figure. No writer stores that (Trip Settings and the cost model refuse Custom without a figure, and an
    /// emptied field goes back to Combined), so only a damaged file could; no check and no flag.
    case unknown
    case checked(FuelRange)

    /// The reserve a stored figure sets: any whole percent from 0 to 50, a figure off the setting's steps included; anything else (an
    /// import can bring 60 or −1) is not set, so the check is off and the row reads off. The one place a stored reserve is read: the check,
    /// Trip Settings' row and its switch all go through it, so the screen and the check cannot disagree. The stored number itself is kept
    /// until he changes it.
    public static func reserve(stored: Int?) -> Int? {
        stored.flatMap { (0...50).contains($0) ? $0 : nil }
    }

    /// What keeps the check from running on `vehicle` at the trip's economy basis, as the check and Trip Settings' row both read it: the
    /// tank or range (`Vehicle.fuelRangeNeed`), then the economy; nil when it can run.
    public static func need(vehicle: Vehicle, mpgBasis: FuelSettings.MPGBasis) -> FuelRangeCheck? {
        if let need = vehicle.fuelRangeNeed { return need }
        guard vehicle.kind != .electric, Energy(vehicle: vehicle, fuel: FuelSettings(mpgBasis: mpgBasis)).hundredths == nil else { return nil }
        if case .custom = mpgBasis { return .unknown }
        return .needsEconomy
    }

    /// The stretches whose range runs out on `day`, in trip order: one warning each on that day's pane.
    public func warnings(onDay day: Int) -> [FuelRange.Stretch] {
        guard case .checked(let range) = self else { return [] }
        return range.stretches.filter { $0.runsOutOnDay == day }
    }

    /// Whether the check cannot vouch for `day` (`FuelRange.notCheckedDays`), so that day's pane says the fuel range is not checked.
    public func isNotChecked(onDay day: Int) -> Bool {
        guard case .checked(let range) = self else { return false }
        return range.notCheckedDays.contains(day)
    }
}

/// A checked trip: its range and every stretch between full tanks.
public struct FuelRange: Hashable, Sendable {
    /// The legs from one full tank to the next: from the trip's start or a Fuel stop to the next Fuel stop or the trip's end.
    public struct Stretch: Hashable, Sendable {
        /// Indices into `TripCostInputs.legs`.
        public let legs: ClosedRange<Int>
        /// The Fuel stop it leaves from; nil for the trip's start.
        public let from: UUID?
        /// The Fuel stop it ends at; nil for the trip's end.
        public let to: UUID?
        /// How long it is: measured, or at least a bound while one of its drives is not measured (an estimate, or still loading).
        public let length: Length
        /// The leg during which the stretch becomes longer than the range, and the day that leg is driven on, whose pane carries the warning;
        /// both nil when it never does.
        public let runsOutOnLeg: Int?
        public let runsOutOnDay: Int?

        public init(legs: ClosedRange<Int>, from: UUID?, to: UUID?, length: Length, runsOutOnLeg: Int?, runsOutOnDay: Int?) {
            self.legs = legs
            self.from = from
            self.to = to
            self.length = length
            self.runsOutOnLeg = runsOutOnLeg
            self.runsOutOnDay = runsOutOnDay
        }
    }

    /// A stretch's length in `unit`, as the warning prints it.
    public enum Length: Hashable, Sendable {
        /// Every drive measured: the sum of their tenths as they show, "No fuel stop for 501.2 mi". Longer than the range when more than ten
        /// times it.
        case measured(tenths: Int)
        /// A drive is not measured (an estimate, or still loading), so only a lower bound is known: the measured drives' shown tenths plus each
        /// other drive's scaled straight line,
        /// rounded down once to a whole unit and printed so, "No fuel stop for at least 427 mi" (tenths would read as measured, 6.1). Longer
        /// than the range when the whole figure is more than it: "at least 427" does not exceed "about 427".
        case atLeast(whole: Int)
    }

    public let unit: DistanceUnit
    /// Whole miles, or kilometers, rounded down: "about 429 mi".
    public let range: Int
    public let stretches: [Stretch]
    /// The days, ascending, the check cannot vouch for: in a stretch with a drive that is not measured, each day from that drive's day up to
    /// the day it is known to run out (which carries the warning instead), or to the stretch's end. Their panes say "fuel range not checked".
    public let notCheckedDays: [Int]

    public init(unit: DistanceUnit, range: Int, stretches: [Stretch], notCheckedDays: [Int] = []) {
        self.unit = unit
        self.range = range
        self.stretches = stretches
        self.notCheckedDays = notCheckedDays
    }
}

extension TripCostInputs {
    /// The fuel range check on these legs and this vehicle (DESIGN 6.7).
    /// - `reservePercent`: `Trip.fuelReservePercent` as stored, read through `FuelRangeCheck.reserve(stored:)`: nil, or outside 0 to 50, is off.
    /// - `fuelStops`: the stops that refill this vehicle, the caller's filter: not skipped, and `StopRole.of(kind, stored:).refill ==
    ///   RefillKind.of(vehicle?.kind)`, so a Fuel stop never recharges an electric vehicle. An id that no leg arrives at ends nothing.
    /// - `unit`: the one the Day pane prints (`DistanceUnit(locale:)`, Settings' override applied); in kilometers the stretches are sums of
    ///   `LegCosts.tenthsOfKilometers` and the range is in kilometers.
    ///
    /// The range is the tank × the economy of the trip's basis (`fuel.mpgBasis`, as fuel is costed) × (1 − the reserve), or for an electric
    /// vehicle its range figure × (1 − the reserve); a plug-in hybrid is gas only, as its cost is. It is rounded down once, in the unit shown, and
    /// a stretch is compared with that shown figure: whatever the sentence names, the two numbers in it agree with the flag. A stretch holding
    /// an estimated drive is judged on its lower bound (`Length.atLeast`): it warns when the bound alone passes the range.
    ///
    /// Silence is never allowed on a day the check could not vouch for. A drive is measured, or it is not (an estimate, or still loading,
    /// the same to this check), and then counts by its lower bound. A stretch may run out on any drive from
    /// its first unmeasured one on, so each day from that drive's day is in `notCheckedDays` up to the day its bound warns (which carries the
    /// warning instead) or, when the bound does not settle it, up to the stretch's end. A measured part that passes the range before any
    /// unmeasured drive is certain, and warns where it passes whatever follows: a later unknown never withdraws it.
    public func fuelRange(reservePercent: Int?, fuelStops: Set<UUID>, unit: DistanceUnit) -> FuelRangeCheck {
        guard let reservePercent = FuelRangeCheck.reserve(stored: reservePercent), let vehicle else { return .off }
        if let need = FuelRangeCheck.need(vehicle: vehicle, mpgBasis: fuel.mpgBasis) { return need }
        let kept = 100 - reservePercent
        // Millionths of a mile, exact: hundredths of a gallon × hundredths of a mpg × the percent kept, or miles × the percent kept × 10^4.
        let millionths: Int
        if vehicle.kind == .electric {
            guard let miles = vehicle.rangeMiles else { return .needsRange }
            millionths = miles * kept * 10_000
        } else {
            // The economy the fuel is costed at, by the trip's basis, in the cost arithmetic's own hundredths.
            guard let tank = positiveHundredths(vehicle.tankGallons), let mpg = Energy(vehicle: vehicle, fuel: fuel).hundredths else { return .unknown }
            millionths = tank * mpg * kept
        }
        // Millionths of a mile × millimeters per mile / 10^12 is kilometers. Both share the factor 64; without it the widest product (10^14 ×
        // 25,146) stays inside Int.
        let range = unit == .miles ? millionths / 1_000_000 : millionths * (millimetersPerMile / 64) / (1_000_000_000_000 / 64)
        let shown = summary.legs.map { unit == .miles ? $0.tenthsOfMiles : $0.tenthsOfKilometers }
        // One fine unit holds a shown tenth and a whole metre exactly: a tenth of a millimetre for miles (a tenth of a mile is 1,609,344 of
        // them), a metre for kilometers. A whole unit is ten tenths.
        let (perTenth, perMetre) = unit == .miles ? (millimetersPerMile, 10_000) : (100, 1)
        let perWhole = perTenth * 10
        var stretches: [FuelRange.Stretch] = [], notChecked = Set<Int>(), first = 0
        for last in legs.indices where last == legs.count - 1 || fuelStops.contains(legEnds[last]) {
            // `passed`: the first drive during which the running sum (the bound, past an unmeasured drive) is more than the range, exactly.
            var fine = 0, passed: Int?, unmeasured: Int?
            for index in first...last {
                if let tenths = shown[index], straightLines[index] == nil { fine += tenths * perTenth } else {
                    fine += (straightLines[index] ?? 0) * perMetre
                    unmeasured = unmeasured ?? index
                }
                if passed == nil, fine > range * perWhole { passed = index }
            }
            // Certain when it passes on measured drives alone; a bound otherwise warns only as printed, whole against whole.
            let warns = (passed.map { $0 < (unmeasured ?? .max) } ?? false) || (unmeasured != nil && fine / perWhole > range)
            let runsOut = warns ? passed : nil, runsOutDay = runsOut.map { legs[$0].dayIndex }
            if let unmeasured, unmeasured <= (runsOut ?? last) {
                notChecked.formUnion((unmeasured...(runsOut ?? last)).map { legs[$0].dayIndex }.filter { $0 != runsOutDay })
            }
            let length = unmeasured == nil ? FuelRange.Length.measured(tenths: fine / perTenth) : .atLeast(whole: fine / perWhole)
            stretches.append(FuelRange.Stretch(legs: first...last, from: first == 0 ? nil : legEnds[first - 1],
                                               to: fuelStops.contains(legEnds[last]) ? legEnds[last] : nil, length: length,
                                               runsOutOnLeg: runsOut, runsOutOnDay: runsOutDay))
            first = last + 1
        }
        return .checked(FuelRange(unit: unit, range: range, stretches: stretches, notCheckedDays: notChecked.sorted()))
    }
}

extension TripCostInputs {
    /// The least the road between two points can be, in whole metres: the house's straight line (`Coordinate.distance`, a great circle on a
    /// sphere of `Coordinate.earthRadiusMeters`, 6,371,008.8 m, IterModel/Geo.swift:13) rounded down to a metre, then scaled by
    /// `leastRoadPerMille` and rounded down once. A NaN is 0 m, still a lower bound.
    public static func leastRoadMeters(from a: Coordinate, to b: Coordinate) -> Int {
        guard let metres = Int(exactly: a.distance(to: b).rounded(.down)) else { return 0 }
        return metres * leastRoadPerMille / 1000
    }

    /// A sphere's great circle overstates the true (WGS84) distance most for a short north–south line at the equator, where the meridian's
    /// radius of curvature is a(1 − e²) = 6,335,439 m against the sphere's 6,371,008.8 m: 0.99442. 994/1000 (floor(1000 × 6,335,439 /
    /// 6,371,008.8)) keeps the scaled line under the true distance anywhere on Earth, so a stretch printed "at least" is at least that.
    public static let leastRoadPerMille = 994
}

extension Vehicle {
    /// What the fuel range check lacks on this vehicle (DESIGN 6.7): `.needsTankSize` with no usable tank size, `.needsRange` for an electric
    /// vehicle with no usable range figure (missing, or outside what the arithmetic takes: a tank in (0, 10,000] gal, a range of 1 to 10,000
    /// mi); nil when it has the figure. Trip Settings' row reads it too, so the row and the check say the same, and a figure the check cannot
    /// use is never a silent check behind a row that reads on.
    public var fuelRangeNeed: FuelRangeCheck? {
        if kind == .electric { return rangeMiles.map { (1...10_000).contains($0) } == true ? nil : .needsRange }
        return positiveHundredths(tankGallons) == nil ? .needsTankSize : nil
    }
}
