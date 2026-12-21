/// Limits on what the arithmetic will take, far above anything a trip has. Beyond them a figure counts as unknown or is clamped, so no
/// input, however absurd, can overflow an `Int` and trap (the web planner's forms bound the same things: MPG 1 to 200, $0.01 to $20).
let maxMeters = 1_000_000_000
let maxDayIndex = 9_999
let maxMilli = 10_000_000
let maxCents = 1_000_000_000_000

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

    /// Whole meters, as the web planner's routes give them. A negative distance counts as 0, and one above a million kilometres is
    /// clamped to it.
    public init(dayIndex: Int, distanceMeters: Int, priceMilli: Int? = nil, hasResult: Bool = true) {
        self.dayIndex = min(max(0, dayIndex), maxDayIndex)
        self.distanceMeters = min(max(0, distanceMeters), maxMeters)
        self.priceMilli = priceMilli
        self.hasResult = hasResult
    }

    /// Iter's `Leg.meters` as it comes. It is rounded to whole meters first (the web's routes are whole meters), and a value that is
    /// not finite, or is beyond a million kilometres, is no result at all.
    public init(dayIndex: Int, meters: Double, priceMilli: Int? = nil, hasResult: Bool = true) {
        let whole = meters.rounded()
        let usable = hasResult && whole.isFinite && whole <= Double(maxMeters)
        self.init(dayIndex: dayIndex, distanceMeters: usable ? Int(max(0, whole)) : 0, priceMilli: priceMilli, hasResult: usable)
    }
}

/// The nights spent after one day's driving, and what they cost in total. Usually one per day.
public struct LodgingCost: Hashable, Sendable {
    /// The day whose drive ends at the lodging. Iter: `OvernightBoundary.afterDay`.
    public let dayIndex: Int
    public let nights: Int
    /// The price of all the nights. nil means not priced yet, which is not the same as a price of 0; so is a price beyond ten billion dollars.
    public let cents: Int?

    public init(dayIndex: Int, nights: Int, cents: Int?) {
        self.dayIndex = min(max(0, dayIndex), maxDayIndex)
        self.nights = min(max(0, nights), 10_000)
        self.cents = cents.flatMap { (0...maxCents).contains($0) ? $0 : nil }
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
