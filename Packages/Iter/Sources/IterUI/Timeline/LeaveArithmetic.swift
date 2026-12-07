import SwiftUI

/// The arithmetic behind a leave-by (DESIGN 4.4, 6.4): window start, − set up, − walk in, − margin, − drive, = leave by, the time
/// the previous stop frees you, and the spare. It opens from the status, or from the Leave row when there is none, as a popover
/// (Mac, iPad) or a disclosure under the row (iPhone), and lists each part labelled, in the engine's order. Parts that do not apply
/// (no walk-in, no previous stop) are left out; a leg with no deadline check has no arithmetic to show.
public struct LeaveArithmetic: View {
    public struct Inputs: Hashable, Sendable {
        public var windowStart: Date
        public var setUp: TimeInterval
        public var walkIn: TimeInterval
        public var margin: TimeInterval
        /// "5 min + 10% of the drive".
        public var marginRule: String?
        public var drive: TimeInterval
        public var leaveBy: Date
        /// When the previous stop frees you, and why ("the sunrise window ends").
        public var freeAt: Date?
        public var freeReason: String?
        public var zone: TimeZone

        public init(windowStart: Date, setUp: TimeInterval, walkIn: TimeInterval, margin: TimeInterval, marginRule: String? = nil, drive: TimeInterval,
                    leaveBy: Date, freeAt: Date? = nil, freeReason: String? = nil, zone: TimeZone) {
            self.windowStart = windowStart
            self.setUp = setUp
            self.walkIn = walkIn
            self.margin = margin
            self.marginRule = marginRule
            self.drive = drive
            self.leaveBy = leaveBy
            self.freeAt = freeAt
            self.freeReason = freeReason
            self.zone = zone
        }
    }

    public let inputs: Inputs

    @Environment(\.locale) private var locale

    public init(_ inputs: Inputs) { self.inputs = inputs }

    private func time(_ d: Date) -> String { TimeText.time(d, in: inputs.zone, locale: locale) }
    private func span(_ s: TimeInterval) -> String { TimeText.shortDuration(s, locale: locale) }

    public var body: some View {
        let i = inputs
        VStack(alignment: .leading, spacing: 4) {
            line(String(localized: "Window starts", bundle: .module, locale: locale, comment: "Leave arithmetic: the light window's start"), time(i.windowStart))
            line(String(localized: "− set up", bundle: .module, locale: locale, comment: "Leave arithmetic: subtract the set-up time"), span(i.setUp))
            if i.walkIn > 0 { line(String(localized: "− walk in", bundle: .module, locale: locale, comment: "Leave arithmetic: subtract the walk-in time"), span(i.walkIn)) }
            line(String(localized: "− margin", bundle: .module, locale: locale, comment: "Leave arithmetic: subtract the safety margin"), span(i.margin), note: i.marginRule)
            line(String(localized: "− drive", bundle: .module, locale: locale, comment: "Leave arithmetic: subtract the drive"), span(i.drive))
            Divider()
            line(String(localized: "= leave by", bundle: .module, locale: locale, comment: "Leave arithmetic: the result"), time(i.leaveBy), strong: true)
            if let free = i.freeAt {
                line(String(localized: "Free at", bundle: .module, locale: locale, comment: "Leave arithmetic: when the previous stop frees you"), time(free), note: i.freeReason)
                line(String(localized: "Spare", bundle: .module, locale: locale, comment: "Leave arithmetic: the time between being free and having to leave"),
                     TimeText.shortDuration(TripText.shownSeconds(from: free, to: i.leaveBy), style: .padded, locale: locale))
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func line(_ label: String, _ value: String, note: String? = nil, strong: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(label).font(strong ? IterFont.subheadline.weight(.semibold) : IterFont.subheadline).foregroundStyle(strong ? IterText.primary : IterText.secondary)
                if let note { Text(note).font(IterFont.caption).foregroundStyle(IterText.secondary) }
            }
            Spacer(minLength: 8)
            Text(value).font(IterFont.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(IterText.primary)
        }
    }
}
