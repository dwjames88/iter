import Foundation

/// The status vocabulary of DESIGN 6.3: one word list, used everywhere, each with the role of 4.2. A leg has the same fit
/// word in the plan and in Go. Words Iter does not use, because they are another product's: Leave Soon, Time to Leave,
/// Good to Know, Where's My…, Tight Connection.
public enum StatusWord: Sendable, Hashable {
    // The fit of a leg (plan, and Go at a stop)
    case fits
    case tight(spare: TimeInterval)
    case doesNotFit(short: TimeInterval)
    // The clock (Go only)
    case onTime
    case nearlyTime
    case leaveNow
    case late(by: TimeInterval)
    case missed
    case atStop
    // The drive basis
    case withTraffic
    case typicalTraffic
    case estimatedNoRoadRoute
    case sample
    // Data
    case quickForecast
    /// "Stale, as of 6:29 AM": `asOf` is the clock time, already written in the place's zone.
    case stale(asOf: String)
    /// "Offline", or "Offline · last update 12:41 PM".
    case offline(lastUpdate: String?)
    case noForecast
    case outOfCoverage
    case confidence(ConfidenceLevel)
    case confirmed(sources: Int)
    case singleSource
    case saved
    case didNotAnswer(source: String)
    case notSetUp(source: String)

    public var role: StatusLabel.Role {
        switch self {
        case .fits, .onTime, .atStop, .withTraffic, .confirmed: .ok
        case .tight, .nearlyTime, .leaveNow, .estimatedNoRoadRoute, .stale, .didNotAnswer: .warning
        case .doesNotFit, .late, .missed: .danger
        case .typicalTraffic, .sample, .quickForecast, .offline, .noForecast, .outOfCoverage, .confidence, .singleSource, .saved, .notSetUp: .info
        }
    }

    public func text(locale: Locale = .current) -> String {
        switch self {
        case .fits:
            return String(localized: "Fits", bundle: .module, locale: locale, comment: "Status: the leg fits with 10 minutes or more to spare")
        case .tight(let spare):
            let d = TimeText.shortDuration(spare, locale: locale)
            return String(localized: "Tight · \(d) spare", bundle: .module, locale: locale, comment: "Status: the leg fits with under 10 minutes to spare, e.g. Tight · 4 min spare")
        case .doesNotFit(let short):
            let d = TimeText.shortDuration(short, locale: locale)
            return String(localized: "Does not fit · short \(d)", bundle: .module, locale: locale, comment: "Status: the leg does not fit, e.g. Does not fit · short 9 min")
        case .onTime:
            return String(localized: "On time", bundle: .module, locale: locale, comment: "Go status: more than 15 minutes before leave-by")
        case .nearlyTime:
            return String(localized: "Nearly time", bundle: .module, locale: locale, comment: "Go status: within 15 minutes of leave-by")
        case .leaveNow:
            return String(localized: "Leave now", bundle: .module, locale: locale, comment: "Go status: at or after leave-by and still ready in time")
        case .late(let by):
            let d = TimeText.shortDuration(by, locale: locale)
            return String(localized: "Late · \(d)", bundle: .module, locale: locale, comment: "Go status: you would be ready after the window starts, e.g. Late · 6 min")
        case .missed:
            return String(localized: "Missed", bundle: .module, locale: locale, comment: "Go status: you would reach the stop after the window ends")
        case .atStop:
            return String(localized: "At stop", bundle: .module, locale: locale, comment: "Go status: you are at the stop")
        case .withTraffic:
            return String(localized: "With traffic", bundle: .module, locale: locale, comment: "Drive basis: a road route with live traffic")
        case .typicalTraffic:
            return String(localized: "Typical traffic", bundle: .module, locale: locale, comment: "Drive basis: a road route with typical traffic")
        case .estimatedNoRoadRoute:
            return String(localized: "Estimated · no road route", bundle: .module, locale: locale, comment: "Drive basis: a straight-line estimate")
        case .sample:
            return String(localized: "Sample", bundle: .module, locale: locale, comment: "Sample numbers")
        case .quickForecast:
            return String(localized: "Quick forecast", bundle: .module, locale: locale, comment: "Data status: the forecast is still improving")
        case .stale(let asOf):
            return String(localized: "Stale, as of \(asOf)", bundle: .module, locale: locale, comment: "Data status: older than its limit, e.g. Stale, as of 6:29 AM")
        case .offline(let last):
            guard let last else { return String(localized: "Offline", bundle: .module, locale: locale, comment: "Data status: no network") }
            return String(localized: "Offline · last update \(last)", bundle: .module, locale: locale, comment: "Data status: no network, with the last update, e.g. Offline · last update 12:41 PM")
        case .noForecast:
            return String(localized: "No forecast", bundle: .module, locale: locale, comment: "Status word: nothing could score the window")
        case .outOfCoverage:
            return String(localized: "Out of coverage", bundle: .module, locale: locale, comment: "Data status: outside every source's coverage")
        case .confidence(let level):
            switch level {
            case .none: return String(localized: "No confidence yet", bundle: .module, locale: locale, comment: "Confidence status: a quick forecast claims none")
            case .low: return String(localized: "Low confidence", bundle: .module, locale: locale, comment: "Confidence status")
            case .medium: return String(localized: "Medium confidence", bundle: .module, locale: locale, comment: "Confidence status")
            case .high: return String(localized: "High confidence", bundle: .module, locale: locale, comment: "Confidence status")
            }
        case .confirmed(let n):
            return String(localized: "Confirmed · \(n) sources", bundle: .module, locale: locale, comment: "Place verification: confirmed by this many sources, e.g. Confirmed · 2 sources")
        case .singleSource:
            return String(localized: "Single source", bundle: .module, locale: locale, comment: "Place verification: one source only")
        case .saved:
            return String(localized: "Saved", bundle: .module, locale: locale, comment: "A place in the library that no search verified")
        case .didNotAnswer(let source):
            return String(localized: "\(source) did not answer", bundle: .module, locale: locale, comment: "A search source failed, e.g. Wikipedia did not answer")
        case .notSetUp(let source):
            return String(localized: "\(source) · Not set up", bundle: .module, locale: locale, comment: "A source that needs a key, e.g. Google · Not set up (never shown as an error)")
        }
    }
}
