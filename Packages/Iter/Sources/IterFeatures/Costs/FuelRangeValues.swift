import Foundation
import IterCosts

/// Trip Settings' Fuel range check row (DESIGN 2.13, 6.7; R12-1) for the vehicle the draft is costed on, every word final.
public struct FuelRangeRowValue: Hashable, Sendable {
    /// The Reserve stepper's steps (2.13): 0% to 50% in steps of 5.
    public static let reserves = Array(stride(from: 0, through: 50, by: 5))
    /// The reserve the check takes when it is turned on (2.13: "15% when first turned on").
    public static let firstReserve = 15

    /// The reserve in force (`FuelRangeCheck.reserve(stored:)`): the stored figure as it is, a figure off the steps included, which the
    /// check runs on (R15-3); nil while off, a stored figure outside 0 to 50 included.
    public var reserve: Int?
    /// The Reserve row's value, the stored figure as it is ("15%", "17%"); nil while off, or while `needs` stands in its place.
    public var reserveText: String?
    /// While on, when the check cannot run, what it needs: "Needs the vehicle's tank size", for an electric vehicle "Needs the vehicle's
    /// range", or "Needs the vehicle's economy" when the vehicle has no figure for the trip's basis. The row opens `vehicleID`'s form, where
    /// each of them is typed.
    public var needs: String?
    public var vehicleID: UUID
    /// The row's foot while on: "Assumes a full tank when the trip starts and at each Fuel stop.", "… a full charge … at each Charge stop." for
    /// an electric vehicle.
    public var foot: String?

    public var isOn: Bool { reserve != nil }

    public init(reserve: Int?, reserveText: String?, needs: String?, vehicleID: UUID, foot: String?) {
        self.reserve = reserve
        self.reserveText = reserveText
        self.needs = needs
        self.vehicleID = vehicleID
        self.foot = foot
    }

    /// Where a press of the stepper goes from `percent`: the nearest step above it (17% → 20%) or below it (17% → 15%); nil past the ends,
    /// where that press is disabled.
    public static func step(from percent: Int, up: Bool) -> Int? {
        up ? reserves.first { $0 > percent } : reserves.last { $0 < percent }
    }

    /// The row for a stored reserve, the vehicle and the trip's economy basis, all read as the check reads them: the reserve through
    /// `FuelRangeCheck.reserve(stored:)`, what is missing through `FuelRangeCheck.need(vehicle:mpgBasis:)`, which refill through `RefillKind.of`.
    public static func row(reservePercent stored: Int?, vehicle: Vehicle, mpgBasis: FuelSettings.MPGBasis, locale: Locale) -> FuelRangeRowValue {
        let reserve = FuelRangeCheck.reserve(stored: stored)
        let need = reserve == nil ? nil : FuelRangeCheck.need(vehicle: vehicle, mpgBasis: mpgBasis)
        let needs: String? = switch need {
        case .needsTankSize?: CostsWords.needsTankSize
        case .needsRange?: CostsWords.needsRange
        case .needsEconomy?: CostsWords.needsEconomy
        default: nil
        }
        return FuelRangeRowValue(
            reserve: reserve,
            reserveText: needs == nil ? reserve.map { CostsWords.reserve($0, locale: locale) } : nil,
            needs: needs,
            vehicleID: vehicle.id,
            foot: reserve == nil ? nil : RefillKind.of(vehicle.kind) == .charge ? CostsWords.fullChargeAssumption : CostsWords.fullTankAssumption)
    }
}

extension TripCostsFrame {
    /// The stops that refill this trip's vehicle (6.7, R15-4): not skipped, and of the role `RefillKind.of` gives its kind, Fuel or Charge, so a
    /// gas station never recharges an electric vehicle, as the stop prices are filtered.
    var fuelStops: Set<UUID> {
        let refill = RefillKind.of(vehicle?.kind)
        return Set(basis.trip.stops.compactMap { stop in
            let costs = stopFields[stop.id] ?? .empty
            return !costs.isSkipped && StopRole.of(stop.kind, stored: costs.role).refill == refill ? stop.id : nil
        })
    }

    /// The trip's check on its saved reserve, its legs and its costing vehicle, in the unit its Day panes print.
    var fuelRange: FuelRangeCheck {
        inputs.fuelRange(reservePercent: fields.fuelReservePercent, fuelStops: fuelStops, unit: unit)
    }

    /// What the check hands a day's pane, as values: one `.noFuelStop` for each stretch whose range runs out on `day`, in trip order,
    /// measured or at least a bound, carrying the refill this vehicle takes ("No fuel stop" / "No charging stop"); and, on a day the check
    /// could not vouch for, its note: "Drives estimated · fuel range not checked" when one of the day's own drives is not measured (an
    /// estimate, or still loading), else "Fuel range not checked · an earlier drive is estimated" (R16-2). `DayPaneFlag.forDay`
    /// orders them and folds the note into the day's one.
    static func fuelRangeFlags(_ check: FuelRangeCheck, inputs: TripCostInputs, onDay day: Int) -> [DayPaneFlag] {
        guard case .checked(let range) = check else { return [] }
        let refill = RefillKind.of(inputs.vehicle?.kind)
        let warnings = check.warnings(onDay: day).map { stretch -> DayPaneFlag in
            switch stretch.length {
            case .measured(let tenths): .noFuelStop(.measured(tenths: tenths), range: range.range, unit: range.unit, refill: refill)
            case .atLeast(let whole): .noFuelStop(.atLeast(whole: whole), range: range.range, unit: range.unit, refill: refill)
            }
        }
        guard check.isNotChecked(onDay: day) else { return warnings }
        let ownUnmeasured = inputs.legs.indices.contains { inputs.legs[$0].dayIndex == day && inputs.straightLines[$0] != nil }
        return warnings + [ownUnmeasured ? .drivesEstimated(fuelRangeNotChecked: true) : .fuelRangeNotChecked]
    }
}
