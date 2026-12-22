import Foundation
import IterCosts
import IterModel
import IterPlan

// The trip's costs store and cost model, as the builder meets them (wave 2R): the day settings and Skip it plans with (E25), and the
// plan it hands the cost model once per recompute (`TripCostBasis`).

extension BuildModel {
    /// What the host calls when the trip opens, before `open()`: the container's one costs store (shared by every window, so two windows on
    /// one trip plan the same day) and, for a window that shows costs, that window's trip cost model (made with the window's undo manager;
    /// held weakly). From here the plan reads the store's day settings and skipped stops, and the model is handed a `TripCostBasis` once
    /// here and once after every recompute that has a trip, never otherwise. A model made without a store (every live container until the
    /// costs are stored) is never attached: it plans as before E25.
    public func attachCosts(store: any CostsStoring, model: TripCostsModel? = nil) {
        costsStore = store
        costsModel = model
        observingCosts = false
        recompute()
        if isOpen { armCostsObservation() }
    }

    /// The trip's day settings as the scheduler takes them (E25, R9-6): the day starts at 8:00 AM unless the trip or the day says otherwise,
    /// the driving limit is 8 h unless set (`DrivingLimit`: no limit is nil), and a latest arrival is a limit only when set.
    static func daySettings(from fields: TripCostFields) -> DaySettings {
        let limit: Int?
        switch DrivingLimit(stored: fields.drivingLimitMinutes) {
        case .minutes(let minutes): limit = minutes
        case .noLimit: limit = nil
        }
        return DaySettings(start: wallTime(minutes: fields.dayStartMinutes ?? 480), startOverrides: fields.dayStartOverrides.mapValues(wallTime),
                           drivingLimitMinutes: limit, latestArrival: fields.latestArrivalMinutes.map(wallTime))
    }

    /// Minutes after local midnight as a wall time, kept inside the day.
    private static func wallTime(minutes: Int) -> LocalTime {
        let day = min(max(minutes, 0), 23 * 60 + 59)
        return LocalTime(hour: day / 60, minute: day % 60)
    }
}
