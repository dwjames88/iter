/// What `energyTenths` counts.
public enum EnergyUnit: Hashable, Sendable {
    case gallons, kilowattHours
}

/// All figures are whole numbers in display units: tenths of a mile, tenths of a gallon or kWh (see `TripCostSummary.unit`), cents.
/// nil is unknown, shown as a dash.
public struct LegCosts: Hashable, Sendable {
    public let tenthsOfMiles: Int?
    public let energyTenths: Int?
    public let fuelCents: Int?
    /// The price this leg was costed at, in thousandths of a dollar per gallon or kWh; nil when none applies.
    public let priceMilli: Int?
    /// The same distance in tenths of a kilometer, rounded once from the meters (DESIGN 6.1: a metric region shows it, and days and trip add these).
    public let tenthsOfKilometers: Int?

    public init(tenthsOfMiles: Int?, energyTenths: Int?, fuelCents: Int?, priceMilli: Int?, tenthsOfKilometers: Int?) {
        self.tenthsOfMiles = tenthsOfMiles
        self.energyTenths = energyTenths
        self.fuelCents = fuelCents
        self.priceMilli = priceMilli
        self.tenthsOfKilometers = tenthsOfKilometers
    }
}

/// One day: sums of that day's legs, and its lodging.
public struct DayCosts: Hashable, Sendable {
    public let tenthsOfMiles: Int?
    public let energyTenths: Int?
    public let fuelCents: Int?
    public let nights: Int
    /// nil when the day has no priced lodging.
    public let lodgingCents: Int?
    public let tenthsOfKilometers: Int?

    public init(tenthsOfMiles: Int?, energyTenths: Int?, fuelCents: Int?, nights: Int, lodgingCents: Int?, tenthsOfKilometers: Int?) {
        self.tenthsOfMiles = tenthsOfMiles
        self.energyTenths = energyTenths
        self.fuelCents = fuelCents
        self.nights = nights
        self.lodgingCents = lodgingCents
        self.tenthsOfKilometers = tenthsOfKilometers
    }

    /// Fuel plus lodging; unknown whenever the fuel is.
    public var totalCents: Int? { fuelCents.map { $0 + (lodgingCents ?? 0) } }
}

public struct TripTotals: Hashable, Sendable {
    public let tenthsOfMiles: Int?
    public let energyTenths: Int?
    public let fuelCents: Int?
    /// The priced lodging only; `unpricedNights` says how many nights are missing from it.
    public let lodgingCents: Int
    public let unpricedNights: Int
    /// Fuel plus lodging; unknown whenever the fuel is.
    public let totalCents: Int?
    /// Nights in all; the trip's day count is Iter's `Trip.dayCount`.
    public let nights: Int
    public let tenthsOfKilometers: Int?

    public init(tenthsOfMiles: Int?, energyTenths: Int?, fuelCents: Int?, lodgingCents: Int, unpricedNights: Int, totalCents: Int?,
                nights: Int, tenthsOfKilometers: Int?) {
        self.tenthsOfMiles = tenthsOfMiles
        self.energyTenths = energyTenths
        self.fuelCents = fuelCents
        self.lodgingCents = lodgingCents
        self.unpricedNights = unpricedNights
        self.totalCents = totalCents
        self.nights = nights
        self.tenthsOfKilometers = tenthsOfKilometers
    }
}

/// The costs of a whole trip. Fuel is in US units; a distance is tenths of a mile and, beside it, tenths of a kilometer for a metric region.
/// That is RULINGS-road-trip RP21: inside a trip a distance shows tenths and every figure derived from shown figures is computed from them
/// as shown, so gallons come from the rounded tenths of a mile, cents from the rounded tenths of a gallon and the price, and days and trip from the rounded legs. Driving
/// time is not here: Iter has its own (`BuildValues.drivingShownMinutes`), and a second one would disagree with it.
public struct TripCostSummary: Hashable, Sendable {
    /// nil without a vehicle.
    public let unit: EnergyUnit?
    /// A plug-in hybrid is costed on its gasoline MPG alone in v1 (SPEC §5.3, `phevGasOnly`); the UI should say so.
    public let plugInHybridGasOnly: Bool
    /// One per input leg, in order.
    public let legs: [LegCosts]
    /// `days[i]` is day index `i`: as many as the `dayCount` asked for, or up to the last day any leg or lodging names.
    public let days: [DayCosts]
    public let totals: TripTotals

    public init(unit: EnergyUnit?, plugInHybridGasOnly: Bool, legs: [LegCosts], days: [DayCosts], totals: TripTotals) {
        self.unit = unit
        self.plugInHybridGasOnly = plugInHybridGasOnly
        self.legs = legs
        self.days = days
        self.totals = totals
    }
}
