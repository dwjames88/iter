import Foundation

/// The words of Trip Settings' Route section and its Fuel range check row alone (DESIGN 2.13, 6.7, R12-1). The Day pane's warning and
/// note are not here: they are composed once, by `DayPaneFlag.shown`/`spoken`, from the flags' templates.
extension CostsWords {
    public static let routeSection = "Route"
    public static let avoidTollsRow = "Avoid tolls"
    public static let avoidHighwaysRow = "Avoid highways"
    /// The Route section's foot (2.13).
    public static let routeFoot = "Applies to the drives Iter plans. Apple Maps may choose its own route when you hand a drive to it."

    public static let fuelRangeCheckRow = "Fuel range check"
    /// The row under the switch (2.13: "a reserve of 0% to 50% in steps of 5").
    public static let reserveRow = "Reserve"

    /// The row's foot while the check is on (2.13), for a vehicle that refills at Fuel stops.
    public static let fullTankAssumption = "Assumes a full tank when the trip starts and at each Fuel stop."
    /// The same for an electric vehicle, which refills at Charge stops (R15-4).
    public static let fullChargeAssumption = "Assumes a full charge when the trip starts and at each Charge stop."
    /// The row when the vehicle has no usable tank size; it opens the vehicle (2.13, 6.7).
    public static let needsTankSize = "Needs the vehicle's tank size"
    /// The same for an electric vehicle with no usable range figure.
    public static let needsRange = "Needs the vehicle's range"
    /// The same when the vehicle has no figure for the trip's economy basis (Highway on a car saved with none); it opens the vehicle.
    public static let needsEconomy = "Needs the vehicle's economy"

    /// "15%".
    public static func reserve(_ percent: Int, locale: Locale) -> String { percent.formatted(.percent.locale(locale)) }
}
