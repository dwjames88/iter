import Foundation

/// What refills a vehicle on the road (the Iter lead, A41 06:12Z and A43 06:20Z): a station that sells fuel, or an EV charger. This is
/// the ONE rule of which a trip's vehicle takes, and every reader calls `RefillKind.of(_:)` rather than keeping a copy: the stop-price
/// filter, a stop's Price here, the fuel range check and its warning, the stops found along the way. The raw values are the stop roles'
/// (`StopRole.fuel`, `StopRole.charge`, IterFeatures).
public enum RefillKind: String, CaseIterable, Hashable, Sendable {
    case fuel = "fuel"
    case charge = "charge"

    /// The refill a vehicle of this kind takes: an electric vehicle charges; gas, diesel, a hybrid and a plug-in hybrid take fuel (a
    /// plug-in hybrid is costed and range-checked on gas, `TripCosts`' gas-only rule); with no vehicle, fuel, as ruled.
    public static func of(_ kind: Vehicle.Kind?) -> RefillKind {
        switch kind {
        case .electric: .charge
        case .gas, .diesel, .hybrid, .plugInHybrid, nil: .fuel
        }
    }
}
