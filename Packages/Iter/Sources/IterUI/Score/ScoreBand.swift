import Foundation

/// The word after a score on cards: "58 Good". A plain value so the UI kit does not depend on `IterSky`; the thresholds stay
/// in `IterSky/SkyTypes.swift` (`LightBand`), and a caller converts with `ScoreBand(rawValue: band.rawValue)`.
/// Poor 0–39, Fair 40–57, Good 58–73, Great 74–87, Epic 88–100.
public enum ScoreBand: Int, CaseIterable, Sendable, Hashable, Comparable {
    case poor, fair, good, great, epic

    public static func < (a: ScoreBand, b: ScoreBand) -> Bool { a.rawValue < b.rawValue }

    /// "Poor", "Fair", "Good", "Great", "Epic".
    public func word(locale: Locale = .current) -> String {
        switch self {
        case .poor: String(localized: "Poor", bundle: .module, locale: locale, comment: "Score band word after a score")
        case .fair: String(localized: "Fair", bundle: .module, locale: locale, comment: "Score band word after a score")
        case .good: String(localized: "Good", bundle: .module, locale: locale, comment: "Score band word after a score")
        case .great: String(localized: "Great", bundle: .module, locale: locale, comment: "Score band word after a score")
        case .epic: String(localized: "Epic", bundle: .module, locale: locale, comment: "Score band word after a score")
        }
    }
}
