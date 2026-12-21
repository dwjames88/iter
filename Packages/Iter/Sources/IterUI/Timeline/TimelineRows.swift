import IterModel
import SwiftUI

// The rows of a day (DESIGN 4.4): a column of rows on a spine. Every row takes plain values. Each row's time is the time above
// it plus the duration shown between them, to the minute (6.1): the rows that show a duration take the two times and compute
// it from them as displayed (`TripText.shownSeconds`), so the column always adds up.

/// What a Leave row says under its title, by the leg's rule (E7): a status when there is a deadline check, otherwise plain
/// secondary text with no symbol.
public enum LeaveDetail: Sendable, Hashable {
    case status(StatusWord)
    /// "Latest time to leave".
    case latestTimeToLeave
    /// "No fixed arrival".
    case noFixedArrival
    /// "Evening before".
    case eveningBefore
    case text(String)

    @MainActor @ViewBuilder func view(locale: Locale) -> some View {
        Group {
            switch self {
            case .status(let word): StatusLabel(word, locale: locale)
            case .latestTimeToLeave: plain(String(localized: "Latest time to leave", bundle: .module, locale: locale, comment: "Leave row: a leave with no deadline check after an overnight stay"))
            case .noFixedArrival: plain(String(localized: "No fixed arrival", bundle: .module, locale: locale, comment: "Leave row: into a lodging or waypoint with no fixed time"))
            case .eveningBefore: plain(String(localized: "Evening before", bundle: .module, locale: locale, comment: "Leave row: an evening-before drive"))
            case .text(let t): plain(t)
            }
        }
    }

    private func plain(_ text: String) -> some View { Text(text).font(IterFont.footnote).foregroundStyle(IterText.secondary) }

    var spoken: String {
        switch self {
        case .status(let word): word.text()
        case .latestTimeToLeave: "Latest time to leave"
        case .noFixedArrival: "No fixed arrival"
        case .eveningBefore: "Evening before"
        case .text(let t): t
        }
    }
}

/// The tappable part of a timeline row: a plain button, with the keyboard focus ring of a custom control (`IterFocusRing`) drawn
/// round it, concentric with `corner`. With no `action` the content is drawn as it is and nothing can take focus.
struct TimelineTap<Content: View>: View {
    var corner: CGFloat
    var action: (() -> Void)?
    @ViewBuilder var content: Content

    var body: some View {
        if let action {
            // The ring sits 6 pt out from the text and 3 pt above and below it; the padding is taken back outside the button, so
            // the text stays where it is.
            Button(action: action) {
                content
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .iterFocusRing(cornerRadius: corner)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .padding(.horizontal, -6)
            .padding(.vertical, -3)
        } else {
            content
        }
    }
}

/// Leave: the leave-by time (it includes the margin), a 10 pt ink dot, "Leave Mesa Arch" in `headline`, and under it one line.
/// While the drive is still being worked out the lane reads "–:––" (a `TimelineTime` of that text): a leave-by on an unrouted drive
/// would be a guess shown as a fact (DESIGN 2.5 States).
public struct LeaveRow: View {
    private let lane: TimelineTime?
    private let leaveBy: Date?
    private let zone: TimeZone?
    public let title: String
    public let detail: LeaveDetail?
    /// The day word, when the day differs from the row above.
    public var dayWord: String?
    public var spine: TimelineSpine
    /// Opens the arithmetic of the leave-by (a popover on the Mac and iPad, a disclosure on the iPhone). nil: not tappable.
    public var action: (() -> Void)?

    @Environment(\.locale) private var locale

    public init(leaveBy: Date, zone: TimeZone, title: String, detail: LeaveDetail? = nil, dayWord: String? = nil, spine: TimelineSpine = .through,
                action: (() -> Void)? = nil) {
        self.lane = nil
        self.leaveBy = leaveBy
        self.zone = zone
        self.title = title
        self.detail = detail
        self.dayWord = dayWord
        self.spine = spine
        self.action = action
    }

    /// A leave whose lane is given as it is to be drawn (`TimelineTime("–:––")` while the drive loads).
    public init(time: TimelineTime, title: String, detail: LeaveDetail? = nil, spine: TimelineSpine = .through, action: (() -> Void)? = nil) {
        self.lane = time
        self.leaveBy = nil
        self.zone = nil
        self.title = title
        self.detail = detail
        self.dayWord = nil
        self.spine = spine
        self.action = action
    }

    public var body: some View {
        TimelineRowFrame(time: laneTime, node: .dot, spine: spine, dash: .below, minHeight: TimelineMetrics.leaveHeight, firstLine: .headline) {
            TimelineTap(corner: 8, action: action) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(IterFont.headline).foregroundStyle(IterText.primary)
                    if let detail { detail.view(locale: locale) }
                }
            }
        }
    }

    private var laneTime: TimelineTime {
        if let lane { return lane }
        guard let leaveBy, let zone else { return TimelineTime("–:––") }
        return TimelineTime(leaveBy, zone: zone, locale: locale, dayWord: dayWord)
    }
}

/// Drive: no time, a dashed spine with a 22 [18] pt circle and the car, "57 min · 41 mi" in `subheadline` medium secondary, and
/// the basis trailing in `footnote`. The duration is the Park time minus the Leave time as displayed. While the drive is being worked
/// out the line reads "Working out the drive…" and the row keeps its height (DESIGN 2.5 States).
public struct DriveRow: View {
    private let figures: (leave: Date, park: Date, meters: Double)?
    /// "With traffic", "Typical traffic", "Estimated" or "Sample".
    public var basis: String?
    public var spine: TimelineSpine

    @Environment(\.locale) private var locale

    public init(leave: Date, park: Date, meters: Double, basis: String? = nil, spine: TimelineSpine = .through) {
        self.figures = (leave, park, meters)
        self.basis = basis
        self.spine = spine
    }

    /// The drive is still being worked out.
    public init(spine: TimelineSpine = .through) {
        self.figures = nil
        self.basis = nil
        self.spine = spine
    }

    public var body: some View {
        TimelineRowFrame(time: nil, node: .car, spine: spine, dash: .both, minHeight: TimelineMetrics.driveHeight, firstLine: .subheadline) {
            let line = Text(lineText).font(IterFont.subheadline.weight(.medium)).foregroundStyle(IterText.secondary)
            // The basis sits trailing on the same line when both fit, else under the drive: a word is never broken to fit.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    line.fixedSize()
                    Spacer(minLength: 8)
                    if let basis { Text(basis).font(IterFont.footnote).foregroundStyle(IterText.secondary).fixedSize() }
                }
                VStack(alignment: .leading, spacing: 0) {
                    line
                    if let basis { Text(basis).font(IterFont.footnote).foregroundStyle(IterText.secondary) }
                }
            }
        }
    }

    private var lineText: String {
        guard let figures else { return String(localized: "Working out the drive…", bundle: .module, locale: locale, comment: "Drive row: the drive time has not come back yet") }
        return TimeText.driveLine(seconds: TripText.shownSeconds(from: figures.leave, to: figures.park), meters: figures.meters, locale: locale)
    }
}

/// Park: the time you park if you leave at leave-by, a 7 pt ring, and "Park · 10 min margin" in `subheadline`; the margin is
/// the time between this row and the next. Into a stop with no deadline it reads "Arrive about" and has no margin. With no
/// walk-in recorded, a second line says so. While the drive is being worked out the lane reads "–:––" and the line is "Park" alone:
/// the margin is a share of a drive that is not known yet.
public struct ParkRow: View {
    private let lane: TimelineTime?
    private let park: Date?
    /// The next row's time: the margin is shown between the two.
    private let next: Date?
    private let zone: TimeZone?
    public var hasWalkIn: Bool
    public var spine: TimelineSpine

    @Environment(\.locale) private var locale

    /// `next` is nil for a stop with no deadline: the row reads "Arrive about" and shows no margin.
    public init(park: Date, next: Date?, zone: TimeZone, hasWalkIn: Bool = true, spine: TimelineSpine = .through) {
        self.lane = nil
        self.park = park
        self.next = next
        self.zone = zone
        self.hasWalkIn = hasWalkIn
        self.spine = spine
    }

    /// A park row whose drive is still being worked out: `time` is `TimelineTime("–:––", weight: .quiet)`.
    public init(time: TimelineTime, hasWalkIn: Bool = true, spine: TimelineSpine = .through) {
        self.lane = time
        self.park = nil
        self.next = nil
        self.zone = nil
        self.hasWalkIn = hasWalkIn
        self.spine = spine
    }

    public var body: some View {
        TimelineRowFrame(time: laneTime, node: .ring, spine: spine, dash: .above, minHeight: TimelineMetrics.stepHeight, firstLine: .subheadline) {
            VStack(alignment: .leading, spacing: 0) {
                Text(line).font(IterFont.subheadline).foregroundStyle(IterText.primary)
                if !hasWalkIn {
                    Text("walk-in time not set", bundle: .module).font(IterFont.footnote).foregroundStyle(IterText.secondary)
                }
            }
        }
    }

    private var laneTime: TimelineTime {
        if let lane { return lane }
        guard let park, let zone else { return TimelineTime("–:––", weight: .quiet) }
        return TimelineTime(park, zone: zone, locale: locale, weight: .quiet)
    }

    private var line: String {
        if lane != nil { return String(localized: "Park", bundle: .module, locale: locale, comment: "Park row while the drive is being worked out") }
        guard let park, let next else { return String(localized: "Arrive about", bundle: .module, locale: locale, comment: "Park row into a stop with no deadline") }
        let m = TimeText.shortDuration(TripText.shownSeconds(from: park, to: next), locale: locale)
        return String(localized: "Park · \(m) margin", bundle: .module, locale: locale, comment: "Park row: the margin before the walk, e.g. Park · 10 min margin")
    }
}

/// Walk in: the park-by time, "Walk in · 50 min". Absent when the walk-in is zero or not set.
public struct WalkInRow: View {
    public let arriveBy: Date
    public let setUpBy: Date
    public let zone: TimeZone
    public var spine: TimelineSpine

    @Environment(\.locale) private var locale

    public init(arriveBy: Date, setUpBy: Date, zone: TimeZone, spine: TimelineSpine = .through) {
        self.arriveBy = arriveBy
        self.setUpBy = setUpBy
        self.zone = zone
        self.spine = spine
    }

    public var body: some View {
        let d = TimeText.shortDuration(TripText.shownSeconds(from: arriveBy, to: setUpBy), locale: locale)
        TimelineRowFrame(time: TimelineTime(arriveBy, zone: zone, locale: locale, weight: .quiet), node: .ring, spine: spine,
                         minHeight: TimelineMetrics.stepHeight, firstLine: .subheadline) {
            Text("Walk in · \(d)", bundle: .module).font(IterFont.subheadline).foregroundStyle(IterText.primary)
        }
    }
}

/// Set up: the set-up-by time, "Set up · 20 min".
public struct SetUpRow: View {
    public let setUpBy: Date
    public let windowStart: Date
    public let zone: TimeZone
    public var spine: TimelineSpine

    @Environment(\.locale) private var locale

    public init(setUpBy: Date, windowStart: Date, zone: TimeZone, spine: TimelineSpine = .through) {
        self.setUpBy = setUpBy
        self.windowStart = windowStart
        self.zone = zone
        self.spine = spine
    }

    public var body: some View {
        let d = TimeText.shortDuration(TripText.shownSeconds(from: setUpBy, to: windowStart), locale: locale)
        TimelineRowFrame(time: TimelineTime(setUpBy, zone: zone, locale: locale, weight: .quiet), node: .ring, spine: spine,
                         minHeight: TimelineMetrics.stepHeight, firstLine: .subheadline) {
            Text("Set up · \(d)", bundle: .module).font(IterFont.subheadline).foregroundStyle(IterText.primary)
        }
    }
}

/// Stop: the window's start, a 26 [20] pt `accent/emphasis` plate with the stop number, and a module (corner 14 [10]) that
/// starts 7 [6] pt clear of the plate: the name in `headline`, the window in words that say what happens at the time shown
/// ("Sunrise · until 8:07 AM") in `footnote` secondary, and the **compact** chip trailing, level with the name; the window line runs
/// the whole width under them. The window line is never truncated: where it does not fit it wraps at its separator and the row grows.
public struct StopRow: View {
    public let windowStart: Date
    public let zone: TimeZone
    public let number: Int
    public let name: String
    /// "Sunrise" and "until 8:07 AM": the two halves of the window line, joined by " · " or wrapped at it. For a stop made with
    /// `init(window:...)` they are built in the body from the environment's locale (so the clock follows it), and these two are empty.
    public let windowName: String
    public let windowDetail: String
    /// The window the line is built from, when the stop was made with `init(window:...)`.
    private let window: (kind: LightWindowKind, end: Date)?
    public let chip: PlaceRowView.Chip?
    /// A third line, only when the skyline changes the window: "Ridge hides the first 8 min" (a morning window) or "Ridge hides the last
    /// 10 min" (an evening window). `mountain.2` at 12 pt [10], 4 pt, then `footnote` secondary, under the window line. The row grows
    /// from 80 to 98 [58 to 72].
    public var terrainNote: String?
    public var dayWord: String?
    public var spine: TimelineSpine
    public var action: () -> Void

    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize

    public init(windowStart: Date, zone: TimeZone, number: Int, name: String, windowName: String, windowDetail: String, chip: PlaceRowView.Chip?,
                terrainNote: String? = nil, dayWord: String? = nil, spine: TimelineSpine = .through, action: @escaping () -> Void = {}) {
        self.windowStart = windowStart
        self.zone = zone
        self.number = number
        self.name = name
        self.windowName = windowName
        self.windowDetail = windowDetail
        self.window = nil
        self.chip = chip
        self.terrainNote = terrainNote
        self.dayWord = dayWord
        self.spine = spine
        self.action = action
    }

    /// A stop whose window line is built by `StopWindowLine` in the environment's locale, so every kind of window reads in the same form.
    public init(window kind: LightWindowKind, start: Date, end: Date, zone: TimeZone, number: Int, name: String, chip: PlaceRowView.Chip?,
                terrainNote: String? = nil, dayWord: String? = nil, spine: TimelineSpine = .through, action: @escaping () -> Void = {}) {
        self.windowStart = start
        self.zone = zone
        self.number = number
        self.name = name
        self.windowName = ""
        self.windowDetail = ""
        self.window = (kind, end)
        self.chip = chip
        self.terrainNote = terrainNote
        self.dayWord = dayWord
        self.spine = spine
        self.action = action
    }

    /// The two halves of the window line.
    private var windowParts: (name: String, detail: String) {
        if let window { return StopWindowLine.parts(window.kind, end: window.end, zone: zone, locale: locale) }
        return (windowName, windowDetail)
    }

    public var body: some View {
        TimelineRowFrame(time: TimelineTime(windowStart, zone: zone, locale: locale, dayWord: dayWord),
                         node: .plate(number: number, symbol: nil), alignment: .centre, spine: spine,
                         minHeight: rowMinHeight) {
            Button(action: action) {
                // The name and the compact chip share the top line; the window line runs the module's whole width under both, so
                // "Golden hour · until 4:56 PM" is on one line like "Sunrise · until 8:07 AM" on every phone. From `accessibility1` the
                // chip moves to its own line under the window line, at its capped size: the score is never dropped.
                let chipOnOwnLine = typeSize >= .accessibility1
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .center, spacing: 0) {
                        Text(name).font(IterFont.headline).foregroundStyle(IterText.primary).fixedSize(horizontal: false, vertical: true).iterProbe("name")
                        Spacer(minLength: 12)
                        if let chip, !chipOnOwnLine { chip.view(size: .compact).iterProbe("chip") }
                    }
                    windowLine.iterProbe("window")
                    if let terrainNote { terrainLine(terrainNote).iterProbe("terrain") }
                    if let chip, chipOnOwnLine { chip.view(size: .compact).iterProbe("chip").padding(.top, 6) }
                }
                .padding(TimelineMetrics.stopPadding)
                // The row is 80 [58], 98 [72] with the terrain line; the module is that less the row's 4 pt above and below.
                .frame(maxWidth: .infinity, minHeight: rowMinHeight - 8, alignment: .leading)
                .iterProbe("module")
                .background { ModuleBackground(corner: TimelineMetrics.moduleCorner) }
                .iterFocusRing(cornerRadius: TimelineMetrics.moduleCorner)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
            .accessibilityAddTraits(.isButton)
        }
    }

    private var rowMinHeight: CGFloat { TimelineMetrics.stopHeight + (terrainNote == nil ? 0 : TimelineMetrics.terrainExtra) }

    /// `mountain.2` at 12 pt [10] (`caption`), 4 pt, then the note in `footnote` secondary: one line, never shortened (it wraps only where
    /// the module is narrower than the line).
    private func terrainLine(_ note: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: "mountain.2").font(IterFont.caption).foregroundStyle(IterText.secondary).accessibilityHidden(true)
            Text(note).font(IterFont.footnote).foregroundStyle(IterText.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// "Sunrise · until 8:07 AM", or on two lines, never truncated.
    private var windowLine: some View {
        let parts = windowParts
        return ViewThatFits(in: .horizontal) {
            Text("\(parts.name) · \(parts.detail)", bundle: .module).font(IterFont.footnote).foregroundStyle(IterText.secondary).fixedSize()
            VStack(alignment: .leading, spacing: 0) {
                Text(parts.name).font(IterFont.footnote).foregroundStyle(IterText.secondary)
                Text(parts.detail).font(IterFont.footnote).foregroundStyle(IterText.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// "Stop 6, Mesa Arch. Sunrise window starts 7:25 AM, until 8:07 AM. Score 82, Great."
    private var spoken: String {
        let n = number.formatted(.number.locale(locale))
        let start = TimeText.time(windowStart, in: zone, locale: locale)
        let parts = windowParts
        var s = String(localized: "Stop \(n), \(name). \(parts.name) \(parts.detail), starts \(start)", bundle: .module, locale: locale,
                       comment: "VoiceOver: a stop row, e.g. Stop 6, Mesa Arch. Sunrise until 8:07 AM, starts 7:25 AM")
        if let terrainNote { s += ". " + terrainNote }
        if let chip, let score = chip.score {
            let v = score.formatted(.number.locale(locale))
            s += ". " + String(localized: "Score \(v)", bundle: .module, locale: locale, comment: "VoiceOver: a score")
            if let band = chip.band { s += ", " + band.word(locale: locale) }
        }
        return s
    }
}

/// The window line of a stop row, in one form for every kind of window: the window's name, then "until" and when it ends
/// (DESIGN 4.4): "Sunrise · until 8:07 AM", "Golden hour · until 4:56 PM", "Blue hour · until 5:26 PM", "Night · until 9:31 PM".
/// DESIGN.md gives the golden-evening line as "Golden hour · sunset 4:56 PM", which is not parallel with the others (a different
/// word after the dot, lower case where the rest say "until"); it is built as "until" here, which is also what it means: the window
/// ends at sunset.
public enum StopWindowLine {
    public static func name(_ kind: LightWindowKind, locale: Locale = .current) -> String {
        switch kind {
        case .goldenMorning: String(localized: "Sunrise", bundle: .module, locale: locale, comment: "Stop row window: golden hour after sunrise")
        case .goldenEvening: String(localized: "Golden hour", bundle: .module, locale: locale, comment: "Stop row window: golden hour before sunset")
        case .blueMorning, .blueEvening: String(localized: "Blue hour", bundle: .module, locale: locale, comment: "Stop row window: civil twilight")
        case .night: String(localized: "Night", bundle: .module, locale: locale, comment: "Stop row window: astronomical night")
        }
    }

    /// "until 8:07 AM".
    public static func detail(end: Date, zone: TimeZone, locale: Locale = .current) -> String {
        let t = TimeText.time(end, in: zone, locale: locale)
        return String(localized: "until \(t)", bundle: .module, locale: locale, comment: "Stop row window: when the window ends, e.g. until 8:07 AM")
    }

    public static func parts(_ kind: LightWindowKind, end: Date, zone: TimeZone, locale: Locale = .current) -> (name: String, detail: String) {
        (name(kind, locale: locale), detail(end: end, zone: zone, locale: locale))
    }
}

/// Spare: the previous stop's departure time, a ring, "Spare 5 h 50 min" in secondary: `leaveBy − departAt`. Shown when it is
/// 10 minutes or more; a smaller spare is the Tight status on the Leave row instead.
public struct SpareRow: View {
    public let freeAt: Date
    public let leaveBy: Date
    public let zone: TimeZone
    public var spine: TimelineSpine

    @Environment(\.locale) private var locale

    public init(freeAt: Date, leaveBy: Date, zone: TimeZone, spine: TimelineSpine = .through) {
        self.freeAt = freeAt
        self.leaveBy = leaveBy
        self.zone = zone
        self.spine = spine
    }

    public var body: some View {
        let d = TimeText.shortDuration(TripText.shownSeconds(from: freeAt, to: leaveBy), style: .padded, locale: locale)
        TimelineRowFrame(time: TimelineTime(freeAt, zone: zone, locale: locale, weight: .quiet), node: .ring, spine: spine,
                         minHeight: TimelineMetrics.stepHeight, firstLine: .subheadline) {
            Text("Spare \(d)", bundle: .module).font(IterFont.subheadline).foregroundStyle(IterText.secondary)
        }
    }
}

/// A lodging or waypoint: the same plate with a bed or the waypoint's symbol. Fixed-time ("Lodging in Moab · by 9:30 PM"),
/// flexible (the lane reads "about" over the estimated arrival; "Fuel in Hanksville · no fixed time · 20 min stop") or an
/// overnight stay ("Lodging in Moab", "Overnight"; a Find Hotels link when the day ends with no lodging stop).
public struct PlaceStopRow<Accessory: View>: View {
    public let time: TimelineTime
    public let symbol: String
    public let title: String
    public let subtitle: String?
    public var spine: TimelineSpine
    @ViewBuilder var accessory: Accessory

    @Environment(\.dynamicTypeSize) private var typeSize

    public init(time: TimelineTime, symbol: String = "bed.double.fill", title: String, subtitle: String? = nil, spine: TimelineSpine = .through,
                @ViewBuilder accessory: () -> Accessory) {
        self.time = time
        self.symbol = symbol
        self.title = title
        self.subtitle = subtitle
        self.spine = spine
        self.accessory = accessory()
    }

    public var body: some View {
        TimelineRowFrame(time: time, node: .plate(number: nil, symbol: symbol), alignment: .centre, spine: spine, minHeight: TimelineMetrics.stopHeight) {
            HStack(alignment: .center, spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(IterFont.headline).foregroundStyle(IterText.primary).fixedSize(horizontal: false, vertical: true)
                    if let subtitle { Text(subtitle).font(IterFont.footnote).foregroundStyle(IterText.secondary).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer(minLength: 12)
                accessory
            }
            .padding(IterModuleMetrics.padding)
            .frame(maxWidth: .infinity, minHeight: TimelineMetrics.stopHeight - 8, alignment: .leading)
            .background { ModuleBackground(corner: TimelineMetrics.moduleCorner) }
            .accessibilityElement(children: .combine)
        }
    }
}

public extension PlaceStopRow where Accessory == EmptyView {
    init(time: TimelineTime, symbol: String = "bed.double.fill", title: String, subtitle: String? = nil, spine: TimelineSpine = .through) {
        self.init(time: time, symbol: symbol, title: title, subtitle: subtitle, spine: spine) { EmptyView() }
    }
}

/// A transfer between days: a Leave row whose line is the transfer sentence of the effective rule (E8), then the drive.
/// "Leave by 6:08 AM · Thu, Dec 10" (the morning of) or "Evening before · arrive about 6:40 PM" (the evening before). A menu
/// chooses Evening Before or Morning Of.
public struct TransferRow: View {
    public let transfer: TripText.Transfer
    public let today: LocalDay
    public let title: String
    public var onChoose: ((TransferTiming) -> Void)?
    public var spine: TimelineSpine

    @Environment(\.locale) private var locale

    public init(transfer: TripText.Transfer, today: LocalDay, title: String, spine: TimelineSpine = .through, onChoose: ((TransferTiming) -> Void)? = nil) {
        self.transfer = transfer
        self.today = today
        self.title = title
        self.spine = spine
        self.onChoose = onChoose
    }

    public var body: some View {
        let parts = TripText.transferParts(transfer, today: today, locale: locale)
        TimelineRowFrame(time: TimelineTime(transfer.leaveBy, zone: transfer.zone, locale: locale), node: .dot, spine: spine, dash: .below,
                         minHeight: TimelineMetrics.leaveHeight, firstLine: .headline) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(IterFont.headline).foregroundStyle(IterText.primary)
                    // "Leave by 6:08 AM · Thu, Dec 10": on one line when it fits, else broken after "Leave by 6:08 AM".
                    SeparatedLine(line: TripText.transfer(transfer, today: today, locale: locale), font: IterFont.footnote, style: AnyShapeStyle(IterText.secondary))
                }
                Spacer(minLength: 8)
                if let onChoose {
                    Menu {
                        Button(String(localized: "Evening Before", bundle: .module, locale: locale, comment: "Transfer rule menu item")) { onChoose(.eveningBefore) }
                        Button(String(localized: "Morning Of", bundle: .module, locale: locale, comment: "Transfer rule menu item")) { onChoose(.morning) }
                    } label: {
                        Image(systemName: "ellipsis.circle").font(IterFont.subheadline).foregroundStyle(IterText.secondary)
                            .frame(minWidth: IterSize.hitTargetPlatform, minHeight: IterSize.hitTargetPlatform)
                    }
                    .menuStyle(.button).buttonStyle(.plain)
                    .accessibilityLabel(String(localized: "Transfer timing", bundle: .module, locale: locale, comment: "VoiceOver: the transfer rule menu"))
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(title). \(parts.lead)\(parts.detail.map { ", " + $0 } ?? "")")
        }
    }
}

/// What a row opens under itself on the iPhone (DESIGN 4.4: the leave-by arithmetic is a disclosure under the row there, a popover on the Mac
/// and iPad): content on the row's content edge with the spine running through it, dashed while it sits inside a drive.
public struct TimelineDetailRow<Content: View>: View {
    public var spine: TimelineSpine
    public var isDashed: Bool
    @ViewBuilder var content: Content

    public init(spine: TimelineSpine = .through, isDashed: Bool = true, @ViewBuilder content: () -> Content) {
        self.spine = spine
        self.isDashed = isDashed
        self.content = content()
    }

    public var body: some View {
        TimelineRowFrame(time: nil, node: .none, spine: spine, dash: isDashed ? .both : [], minHeight: 0, firstLine: .subheadline) { content }
    }
}

/// Add Stop: the row that ends a day, on the spine: a dashed plus on the spine's centre and the label on the content edge, 44 [32] pt
/// high (DESIGN 2.5, wireframe 10). The spine ends at the plus, so the row takes `.end` in a column and `.alone` after nothing.
public struct AddStopRow: View {
    public var spine: TimelineSpine
    public var action: () -> Void

    @Environment(\.locale) private var locale

    public init(spine: TimelineSpine = .end, action: @escaping () -> Void = {}) {
        self.spine = spine
        self.action = action
    }

    public var body: some View {
        TimelineRowFrame(time: nil, node: .addStop, alignment: .centre, spine: spine, minHeight: IterSize.hitTargetPlatform, firstLine: .body) {
            TimelineTap(corner: 8, action: action) {
                Text("Add Stop", bundle: .module).font(IterFont.body).foregroundStyle(IterText.primary)
                    .frame(minHeight: IterSize.hitTargetPlatform - 8, alignment: .leading)
            }
        }
    }
}

/// The spoken sentence for a leave and its drive, which VoiceOver reads as one element (DESIGN 4.4): "Leave Mesa Arch by 1:57 PM.
/// Drive 57 minutes to Delicate Arch, with a 10 minute margin. Fits." The margin is the one the Park row shows: the difference of the
/// two times as displayed.
public enum TimelineSpeech {
    public static func leg(leaveTitle: String, leaveBy: Date, zone: TimeZone, destination: String, driveSeconds: TimeInterval, marginSeconds: TimeInterval?,
                           detail: LeaveDetail?, locale: Locale = .current) -> String {
        let time = TimeText.time(leaveBy, in: zone, locale: locale)
        let drive = TimeText.duration(driveSeconds, width: .wide, locale: locale)
        var s = String(localized: "\(leaveTitle) by \(time).", bundle: .module, locale: locale, comment: "VoiceOver: a leave row, e.g. Leave Mesa Arch by 1:57 PM.")
        if let marginSeconds {
            let m = Int((marginSeconds / 60).rounded())
            s += " " + String(localized: "Drive \(drive) to \(destination), with a \(m) minute margin.", bundle: .module, locale: locale,
                              comment: "VoiceOver: a drive row, e.g. Drive 57 minutes to Delicate Arch, with a 10 minute margin.")
        } else {
            s += " " + String(localized: "Drive \(drive) to \(destination).", bundle: .module, locale: locale, comment: "VoiceOver: a drive row without a margin")
        }
        if let detail { s += " " + (detail.spokenText(locale: locale)) + "." }
        return s
    }
}

extension LeaveDetail {
    func spokenText(locale: Locale) -> String {
        switch self {
        case .status(let word): word.text(locale: locale)
        case .latestTimeToLeave: String(localized: "Latest time to leave", bundle: .module, locale: locale, comment: "Leave row: a leave with no deadline check after an overnight stay")
        case .noFixedArrival: String(localized: "No fixed arrival", bundle: .module, locale: locale, comment: "Leave row: into a lodging or waypoint with no fixed time")
        case .eveningBefore: String(localized: "Evening before", bundle: .module, locale: locale, comment: "Leave row: an evening-before drive")
        case .text(let t): t
        }
    }
}

public extension View {
    /// Reads a leave and its drive as one element with this sentence.
    func timelineLeg(spoken: String) -> some View {
        accessibilityElement(children: .ignore).accessibilityLabel(spoken)
    }
}
