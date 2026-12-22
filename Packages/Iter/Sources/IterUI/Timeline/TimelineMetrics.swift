import SwiftUI

/// The timeline's measured lane (DESIGN 4.4). The time lane is as wide as the widest time the clock format can show at the
/// current text size, measured once ("10:40 AM" in `body` semibold): 76 [60] with a 12-hour clock and 52 [42] with a 24-hour
/// clock, at the default size. Times are right-aligned in it and are never shortened or set smaller to fit. The spine's
/// centre is `timeline/spineGap` after the lane; content starts `timeline/contentGap` after the spine's centre. From
/// `accessibility2` the lane collapses and each time sits above its row's content.
public enum TimelineMetrics {
    /// `body` semibold with tabular digits: the type of a time in the lane.
    static let timeToken = TypographyToken("timeline/time", .body, .semibold, .standard, monoDigits: true, mac: .init(.body, .semibold),
                                           "A time in the timeline's lane.")

    /// The lane's width for a locale's clock at a text size.
    public static func laneWidth(locale: Locale, dynamicTypeSize: DynamicTypeSize = .large) -> CGFloat {
        FontMeasure.widestTime(token: timeToken, locale: locale, dynamicTypeSize: dynamicTypeSize)
    }

    public static func laneWidth(timeStyle: ScoreChipMetrics.TimeStyle, dynamicTypeSize: DynamicTypeSize = .large) -> CGFloat {
        laneWidth(locale: timeStyle.sampleLocale, dynamicTypeSize: dynamicTypeSize)
    }

    /// The lane has gone: the text size from which a time sits above its row's content.
    public static let collapsesFrom = DynamicTypeSize.accessibility2

    // Row minimum heights (iOS, Mac).
    #if os(macOS)
    static let leaveHeight: CGFloat = 38, driveHeight: CGFloat = 26, stepHeight: CGFloat = 24, stopHeight: CGFloat = 58, skippedHeight: CGFloat = 32
    static let stopPadding: CGFloat = 10, terrainExtra: CGFloat = 14
    static let plate: CGFloat = 20, driveNode: CGFloat = 18, dot: CGFloat = 10, ring: CGFloat = 7
    static let moduleCorner: CGFloat = 10
    #else
    static let leaveHeight: CGFloat = 52, driveHeight: CGFloat = 36, stepHeight: CGFloat = 34, stopHeight: CGFloat = 80, skippedHeight: CGFloat = 44
    static let stopPadding: CGFloat = 12, terrainExtra: CGFloat = 18
    static let plate: CGFloat = 26, driveNode: CGFloat = 22, dot: CGFloat = 10, ring: CGFloat = 7
    static let moduleCorner: CGFloat = 14
    #endif
    static let spineWidth: CGFloat = 2
}
