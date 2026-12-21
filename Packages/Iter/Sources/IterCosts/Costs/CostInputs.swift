/// Limits on what the arithmetic will take, far above anything a trip has (the web planner's forms bound the same things: MPG 1 to 200,
/// $0.01 to $20). A figure beyond them is unknown, never replaced by a plausible number, and none can overflow an `Int` and trap: no
/// single leg, price or division does. (Only a sum of about 150,000 maximal legs could.)
let maxMeters = 1_000_000_000
let maxDayIndex = 9_999
let maxMilli = 10_000_000
let maxCents = 1_000_000_000_000
let maxNights = 10_000

/// One drive between two stops. A leg whose route is not known yet (`hasResult` false) makes every day and trip figure that
/// includes it unknown, never a partial sum. Only the distance is needed: Iter owns driving time.
public struct CostLeg: Hashable, Sendable {
    /// 0-based day the drive is made on. Iter: `TripDriveItem.drivenOnDay`.
    public let dayIndex: Int
    public let distanceMeters: Int
    /// This leg's own gasoline price in thousandths of a dollar per gallon (SPEC §11.6: a station's price); nil takes the trip's.
    /// An electric vehicle ignores it: it is a gas price, and the leg is charged at the electricity price.
    public let priceMilli: Int?
    public let hasResult: Bool

    /// Whole meters, as the web planner's routes give them. A distance below 0 or beyond a million kilometres, or a day outside
    /// 0...9,999, is no result (unknown), never a clamped figure: a negative distance is an upstream bug, and a dash shows it. Such a
    /// leg is still kept on the nearest valid day so that that day, and with it the trip, reads unknown.
    public init(dayIndex: Int, distanceMeters: Int, priceMilli: Int? = nil, hasResult: Bool = true) {
        let usable = hasResult && (0...maxDayIndex).contains(dayIndex) && (0...maxMeters).contains(distanceMeters)
        self.dayIndex = min(max(0, dayIndex), maxDayIndex)
        self.distanceMeters = usable ? distanceMeters : 0
        self.priceMilli = priceMilli
        self.hasResult = usable
    }

    /// Iter's `Leg.meters` as it comes, rounded to whole meters first (the web's routes are whole meters). The rules of the other
    /// initialiser apply; NaN and infinity are out of range.
    public init(dayIndex: Int, meters: Double, priceMilli: Int? = nil, hasResult: Bool = true) {
        let whole = meters.rounded()
        self.init(dayIndex: dayIndex, distanceMeters: whole.isFinite && whole.magnitude <= Double(maxMeters) ? Int(whole) : -1,
                  priceMilli: priceMilli, hasResult: hasResult)
    }
}

/// The nights spent after one day's driving, and what they cost in total. Usually one per day.
public struct LodgingCost: Hashable, Sendable {
    /// The day whose drive ends at the lodging. Iter: `OvernightBoundary.afterDay`.
    public let dayIndex: Int
    public let nights: Int
    /// The price of all the nights. nil means not priced yet, which is not the same as a price of 0. A price beyond ten billion dollars,
    /// or a stay on a day outside 0...9,999 or of more than 10,000 nights or fewer than 0, is out of range and counts as unpriced.
    public let cents: Int?

    public init(dayIndex: Int, nights: Int, cents: Int?) {
        let usable = (0...maxDayIndex).contains(dayIndex) && (0...maxNights).contains(nights)
        self.dayIndex = min(max(0, dayIndex), maxDayIndex)
        self.nights = min(max(0, nights), maxNights)
        self.cents = usable ? cents.flatMap { (0...maxCents).contains($0) ? $0 : nil } : nil
    }
}

/// The trip's fuel assumptions. Prices are thousandths of a dollar (the web planner's `priceMilli`): $3.098 a gallon is 3098.
public struct FuelSettings: Hashable, Sendable {
    /// Which miles-per-gallon figure of the vehicle costs the trip. `custom(nil)` is "custom chosen, no number typed yet": unknown.
    public enum MPGBasis: Hashable, Sendable {
        case combined, highway, custom(Double?)
    }

    public var mpgBasis: MPGBasis
    public var gasPriceMilli: Int?
    /// Thousandths of a dollar per kWh.
    public var electricityPriceMilli: Int?

    public init(mpgBasis: MPGBasis = .combined, gasPriceMilli: Int? = nil, electricityPriceMilli: Int? = nil) {
        self.mpgBasis = mpgBasis
        self.gasPriceMilli = gasPriceMilli
        self.electricityPriceMilli = electricityPriceMilli
    }

    /// Dollars to thousandths, rounded and not truncated: 1.005 × 1000 is 1004.9999999999999 in floating point and must give 1005.
    /// nil for a negative or non-finite amount.
    public static func milli(fromDollars dollars: Double) -> Int? {
        guard let milli = Int(exactly: (dollars * 1000).rounded()), milli >= 0 else { return nil }
        return milli
    }
}
