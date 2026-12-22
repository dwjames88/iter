import IterModel
import IterPlan

/// The one reading of a trip's stored day fields: what Trip Settings shows and what the scheduler is given come from here, so the
/// two cannot drift. The scheduler's nils differ from the stored ones: its `drivingLimitMinutes` nil is no limit, where the stored nil
/// is 8 h and 0 is no limit, so the limit passes through `DrivingLimit` and nowhere else.
extension TripCostFields {
    /// 8:00 AM: a day's start when he has set none (DESIGN 2.13). The caller's default; the scheduler's nil is no start at all.
    public static let defaultDayStart = LocalTime(hour: 8, minute: 0)

    /// A stored time of day; nil for none, and for minutes outside one day, which are unknown and never clamped into it.
    public static func timeOfDay(_ minutes: Int?) -> LocalTime? {
        guard let minutes, (0..<1_440).contains(minutes) else { return nil }
        return LocalTime(hour: minutes / 60, minute: minutes % 60)
    }

    /// The trip's days as the scheduler takes them: its start (8:00 AM untouched), each of its `dayCount` days' own start, its driving
    /// limit (8 h untouched; nil, the scheduler's no limit, only for "No limit") and its latest arrival. An untouched trip is not
    /// `DaySettings.none`: once wired, it is timed from 8:00 AM with an 8 h limit, as Trip Settings shows it.
    public func daySettings(dayCount: Int) -> DaySettings {
        let limit: Int? = switch DrivingLimit(stored: drivingLimitMinutes) {
        case .noLimit: nil
        case .minutes(let minutes): minutes
        }
        return DaySettings(start: Self.timeOfDay(dayStartMinutes) ?? Self.defaultDayStart,
                           startOverrides: dayStartOverrides.filter { $0.key >= 0 && $0.key < dayCount }.compactMapValues { Self.timeOfDay($0) },
                           drivingLimitMinutes: limit,
                           latestArrival: Self.timeOfDay(latestArrivalMinutes))
    }
}
