import Foundation

/// The caption under a chip (DESIGN 4.1, `caption2`): the day word, then " · " and the zone's abbreviation when the place's clock offset
/// differs from the device's at that instant (`FindScore.zoneAbbreviation(comparedTo:)`).
///
/// **A time whose zone is an estimate** (`FindScore.zoneIsEstimate`): the instant is exact and only the clock it is read on is a guess,
/// so the chip is drawn as normal and the caption always names the offset the time is shown in: "tomorrow · GMT−7", and "GMT−7" alone
/// when the day is today. VoiceOver adds "local time zone not confirmed".
///
/// Plain values: IterUI does not know `FindScore`. The screens worker maps `dayWord` (`TimeText.dayWord`, nil today),
/// `zoneAbbreviation` (`FindScore.zoneAbbreviation(comparedTo:)`) and `zoneIsEstimate` (`FindScore.zoneIsEstimate`) onto it, and passes the
/// place's zone and the window's start to `make` for the estimate's offset.
public struct ChipCaption: Hashable, Sendable {
    /// "tomorrow", "Sat"; nil when the day is today.
    public var dayWord: String?
    /// "PST": the zone's abbreviation when the offsets differ; nil when they do not.
    public var zoneAbbreviation: String?
    /// The zone is a guess from longitude.
    public var zoneIsEstimate: Bool
    /// "GMT−7": the offset the time is shown in, for an estimated zone. Built by `make`.
    public var estimatedOffset: String?
    /// "GMT minus 7", for VoiceOver.
    public var estimatedOffsetSpoken: String?

    public init(dayWord: String? = nil, zoneAbbreviation: String? = nil, zoneIsEstimate: Bool = false, estimatedOffset: String? = nil,
                estimatedOffsetSpoken: String? = nil) {
        self.dayWord = dayWord
        self.zoneAbbreviation = zoneAbbreviation
        self.zoneIsEstimate = zoneIsEstimate
        self.estimatedOffset = estimatedOffset
        self.estimatedOffsetSpoken = estimatedOffsetSpoken
    }

    /// A caption with an estimate's offset read from the place's zone at the window's start (a fixed-offset zone such as `Etc/GMT+7`).
    public static func make(dayWord: String?, zoneAbbreviation: String?, zoneIsEstimate: Bool, zone: TimeZone, start: Date,
                            locale: Locale = .current) -> ChipCaption {
        ChipCaption(dayWord: dayWord, zoneAbbreviation: zoneIsEstimate ? nil : zoneAbbreviation, zoneIsEstimate: zoneIsEstimate,
                    estimatedOffset: zoneIsEstimate ? TimeText.gmtOffset(zone, at: start) : nil,
                    estimatedOffsetSpoken: zoneIsEstimate ? TimeText.gmtOffsetSpoken(zone, at: start, locale: locale) : nil)
    }

    /// What is printed: "tomorrow · PST", "tomorrow", "tomorrow · GMT−7", "GMT−7"; nil when there is nothing to say.
    public var text: String? {
        let tail = zoneIsEstimate ? estimatedOffset : zoneAbbreviation
        let parts = [dayWord, tail].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

public extension TimeText {
    /// "GMT−7", "GMT+5:30": the offset a zone has at an instant, with a true minus sign.
    static func gmtOffset(_ zone: TimeZone, at date: Date) -> String {
        if zone.secondsFromGMT(for: date) == 0 { return "GMT" }
        let (sign, hours, minutes) = offsetParts(zone, at: date)
        return "GMT" + sign + String(hours) + (minutes == 0 ? "" : ":" + String(format: "%02d", minutes))
    }

    /// "GMT minus 7", "GMT plus 5:30": the same, for VoiceOver.
    static func gmtOffsetSpoken(_ zone: TimeZone, at date: Date, locale: Locale = .current) -> String {
        if zone.secondsFromGMT(for: date) == 0 { return "GMT" }
        let (sign, hours, minutes) = offsetParts(zone, at: date)
        let amount = String(hours) + (minutes == 0 ? "" : ":" + String(format: "%02d", minutes))
        if sign == "−" { return String(localized: "GMT minus \(amount)", bundle: .module, locale: locale, comment: "VoiceOver: a time zone's offset, e.g. GMT minus 7") }
        return String(localized: "GMT plus \(amount)", bundle: .module, locale: locale, comment: "VoiceOver: a time zone's offset, e.g. GMT plus 5:30")
    }

    private static func offsetParts(_ zone: TimeZone, at date: Date) -> (sign: String, hours: Int, minutes: Int) {
        let seconds = zone.secondsFromGMT(for: date)
        let total = abs(seconds) / 60
        return (seconds < 0 ? "−" : "+", total / 60, total % 60)
    }
}
