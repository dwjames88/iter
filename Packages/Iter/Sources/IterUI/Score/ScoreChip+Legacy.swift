import IterModel
import SwiftUI

// The old `ScoreChip` API, for the old screens and the widgets until phase 2 deletes them (DESIGN 4.7). It draws the new
// chip: `small` is `regular`, `pin` is `compact`, a range reads as its start, and a chip with no time line is compact.
// Nothing new may call this.

public extension ScoreChip {
    /// How the time inside the old chip read.
    enum TimeStyle: Hashable, Sendable {
        case start
        case range
        case none
    }

    init(kind: LightWindowKind, start: Date, end: Date? = nil, score: Int?, zone: TimeZone, locale: Locale = .current,
         size: Size = .regular, timeStyle: TimeStyle = .start, isLowConfidence: Bool = false, isTomorrow: Bool = false,
         isLoading: Bool = false, isSelected: Bool = false) {
        var state: State = []
        if isLowConfidence { state.insert(.lowConfidence) }
        if isLoading { state.insert(.loading) }
        if isSelected { state.insert(.selected) }
        if score == nil && !isLoading { state.insert(.noForecast) }
        self.init(kind: kind, time: start, zone: zone, score: score, size: timeStyle == .none ? .compact : size, state: state,
                  dayWord: isTomorrow ? String(localized: "tomorrow", bundle: .module, locale: locale, comment: "Day word") : nil)
    }

    /// "Sunset, 18:14, score 64"; "Sunset, tomorrow at 18:14, score 64"; no score part when unscored.
    static func accessibilityText(kind: LightWindowKind, start: Date, zone: TimeZone, locale: Locale = .current,
                                  score: Int?, isTomorrow: Bool = false, isLowConfidence: Bool = false) -> String {
        let name = LightText.name(kind)
        let time = TimeText.time(start, in: zone, locale: locale)
        var text = isTomorrow
            ? String(localized: "\(name), tomorrow at \(time)", bundle: .module, locale: locale,
                     comment: "VoiceOver: a window tomorrow, with its time")
            : String(localized: "\(name), \(time)", bundle: .module, locale: locale,
                     comment: "VoiceOver: a window with its time")
        if let score {
            let n = score.formatted(.number.locale(locale))
            text += String(localized: ", score \(n)", bundle: .module, locale: locale, comment: "VoiceOver: appended score")
            if isLowConfidence {
                text += String(localized: ", low confidence", bundle: .module, locale: locale, comment: "VoiceOver: appended confidence")
            }
        }
        return text
    }
}
