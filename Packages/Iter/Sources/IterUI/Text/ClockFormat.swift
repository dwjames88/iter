import Foundation

/// Settings ▸ General ▸ Time Format. The system's clock is the default; the setting overrides it. A component reads the
/// clock from its environment's `locale`, so the override travels as a locale (`Locale.applying(_:)`), and a render with
/// `-IterClock 12` or `24` is the same thing.
public enum ClockFormat: String, CaseIterable, Sendable, Hashable {
    case system, twelveHour, twentyFourHour

    public init?(launchValue: String) {
        switch launchValue {
        case "12": self = .twelveHour
        case "24": self = .twentyFourHour
        default: return nil
        }
    }
}

/// Settings ▸ General ▸ Units.
public enum UnitsFormat: String, CaseIterable, Sendable, Hashable {
    case system, imperial, metric
}

public extension Locale {
    /// This locale with the clock the setting asks for. `.system` returns it unchanged.
    func applying(_ clock: ClockFormat) -> Locale {
        guard clock != .system else { return self }
        var parts = Locale.Components(locale: self)
        parts.hourCycle = clock == .twelveHour ? .oneToTwelve : .zeroToTwentyThree
        return Locale(components: parts)
    }

    /// This locale with the units the setting asks for. `.system` returns it unchanged.
    func applying(_ units: UnitsFormat) -> Locale {
        guard units != .system else { return self }
        var parts = Locale.Components(locale: self)
        parts.measurementSystem = units == .imperial ? .us : .metric
        return Locale(components: parts)
    }

    /// Whether this locale writes the time on a 12-hour clock.
    var usesTwelveHourClock: Bool { hourCycle == .oneToTwelve || hourCycle == .zeroToEleven }

    /// Whether distances are miles (the US and the UK road convention).
    var usesMiles: Bool { measurementSystem == .us || measurementSystem == .uk }
}
