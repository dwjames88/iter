import SwiftUI
import IterFeatures
import IterModel
import IterSky
import IterUI

/// The Timing module of a stop's card (DESIGN 2.4 module 2a, "the window picker, set-up minutes, dwell"; the words are the lead's ruling of 25 Dec): what a person changes about
/// one stop's time. A light stop has its light window, its set-up time and its time at the stop; a waypoint or a lodging has a Fixed arrival switch and, while it is on, the time
/// to arrive by, and its time at the stop. The rows are system controls, each a plain `TripEditActions` call, so one undo step each, and they need no costs store. Shared: the
/// card on the iPhone, the iPad's sidebar and the Mac's inspector and floating card draw this one piece, and the Mac's stop page after them.
struct StopDetailsSection: View {
    let models: PanelModels
    let tripID: UUID
    let stopID: UUID

    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize

    typealias Words = TripEditActions.TimingWords

    /// The rows a stop has, in order: the light window, set-up and time at stop for a light stop; the switch, the time (while it is on) and the time at stop for the rest.
    enum Row: Equatable { case lightWindow, setUp, timeAtStop, fixedArrival, arriveBy }

    static func rows(for t: StopTiming) -> [Row] {
        if t.kind == .light { return (t.windows.isEmpty ? [] : [.lightWindow]) + [.setUp, .timeAtStop] }
        return [.fixedArrival] + (t.fixedArrival == nil ? [] : [.arriveBy]) + [.timeAtStop]
    }

    private var actions: TripEditActions { TripEditActions(models: models, tripID: tripID) }

    var body: some View {
        if let t = actions.timing(for: stopID) {
            IterUI.ModuleCard(title: Words.title) {
                VStack(alignment: .leading, spacing: IterSpace.md) {
                    ForEach(Self.rows(for: t), id: \.self) { row in
                        view(for: row, t)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .contain)
            }
        }
    }

    @ViewBuilder private func view(for row: Row, _ t: StopTiming) -> some View {
        switch row {
        case .lightWindow:
            line(Words.lightWindow, probe: "timing.lightWindow") {
                // The kit's picker (`LightWindowPicker`) keeps its closed label at a fixed size, which stays small at the accessibility sizes; this is the same menu, the same titles
                // (each window with its time and score), with a label that scales with the text.
                Menu {
                    Picker(Words.lightWindow, selection: Binding(get: { t.session }, set: { actions.setLightWindow(stopID, to: $0) })) {
                        ForEach(t.windows) { w in
                            Label(LightWindowPicker.Option(kind: w.kind, start: w.start, end: w.end, score: w.score).title(in: t.zone, locale: locale), systemImage: LightText.symbol(w.kind)).tag(w.kind)
                        }
                    }
                    .pickerStyle(.inline).labelsHidden()
                } label: {
                    Text(LightText.name(t.session)).font(IterFont.body)
                }
                .menuIndicator(.visible)
                .accessibilityLabel(Text(Words.lightWindow))
                .accessibilityValue(Text(LightText.name(t.session)))
            }
        case .setUp:
            line(Words.setUpTime, probe: "timing.setUp") {
                HStack(spacing: IterSpace.sm) {
                    Text(Self.minutesText(t.setUpMinutes, locale: locale)).font(IterFont.subheadline).monospacedDigit()
                    Stepper(Words.setUpTime, value: Binding(get: { t.setUpMinutes }, set: { actions.setSetUp(stopID, minutes: $0) }),
                            in: TripEditActions.setUpMinutes, step: TripEditActions.setUpStep)
                        .labelsHidden()
                }
                .accessibilityElement(children: .combine)
                .accessibilityValue(Text(Self.minutesText(t.setUpMinutes, locale: locale)))
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: actions.setSetUp(stopID, minutes: t.setUpMinutes + TripEditActions.setUpStep)
                    case .decrement: actions.setSetUp(stopID, minutes: t.setUpMinutes - TripEditActions.setUpStep)
                    @unknown default: break
                    }
                }
            }
        case .timeAtStop:
            VStack(alignment: .leading, spacing: IterSpace.xs) {
                line(Words.timeAtStop, probe: "timing.timeAtStop") {
                    Picker(Words.timeAtStop, selection: Binding(get: { t.dwellMinutes }, set: { actions.setDwell(stopID, minutes: $0) })) {
                        ForEach(Self.dwellChoices(for: t), id: \.self) { Text(Self.dwellName(minutes: $0, kind: t.kind, locale: locale)).tag($0) }
                    }
                    .pickerStyle(.menu).labelsHidden()
                }
                if let note = Self.readOnlyLine(for: t, locale: locale) {
                    Text(note).font(IterFont.footnote).foregroundStyle(IterText.secondary).fixedSize(horizontal: false, vertical: true).iterProbe("timing.readOnly")
                }
            }
        case .fixedArrival:
            Toggle(isOn: Binding(get: { t.fixedArrival != nil }, set: { on in
                if on { actions.fixArrival(stopID) } else { actions.freeArrival(stopID) }
            })) {
                Text(Words.fixedArrival).font(IterFont.subheadline).frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            .frame(minHeight: IterSize.hitTargetPlatform)
            .iterProbe("timing.fixedArrival")
        case .arriveBy:
            line(Words.arriveBy, probe: "timing.arriveBy") {
                DatePicker(Words.arriveBy, selection: Binding(get: { Self.date(for: t.fixedArrival ?? t.planArrival ?? LocalTime(hour: 12, minute: 0)) },
                                                              set: { actions.setArrival(stopID, to: Self.localTime(of: $0)) }), displayedComponents: .hourAndMinute)
                    .labelsHidden().datePickerStyle(.compact).environment(\.timeZone, Self.utc)
            }
        }
    }

    /// A label beside its control where both fit on the one line, and the label on its own line with the control under it where they do not and from the accessibility sizes, so the
    /// control never squeezes the word and the word is never broken or shortened (DESIGN 9). The label is one whole line either way.
    @ViewBuilder private func line<Control: View>(_ label: String, probe: String, @ViewBuilder control: () -> Control) -> some View {
        Group {
            if typeSize.isAccessibilitySize {
                stacked(label, probe: probe, control: control())
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: IterSpace.md) {
                        labelText(label, probe: probe).fixedSize()
                        Spacer(minLength: IterSpace.md)
                        control().fixedSize().iterProbe(probe + ".control")
                    }
                    stacked(label, probe: probe, control: control())
                }
            }
        }
        .frame(minHeight: IterSize.hitTargetPlatform)
        .iterProbe(probe)
    }

    private func stacked<Control: View>(_ label: String, probe: String, control: Control) -> some View {
        VStack(alignment: .leading, spacing: IterSpace.xs) {
            labelText(label, probe: probe)
            // Under its label the control has the card's width, so a long value wraps inside the card and never runs past its edge.
            control.frame(maxWidth: .infinity, alignment: .leading).iterProbe(probe + ".control")
        }
    }

    private func labelText(_ label: String, probe: String) -> some View {
        Text(label).font(IterFont.subheadline).fixedSize(horizontal: false, vertical: true).accessibilityHidden(true).iterProbe(probe + ".label")
    }

    // MARK: Values and words

    /// "20 min": the app's duration form.
    static func minutesText(_ minutes: Int, locale: Locale) -> String { TimeText.duration(TimeInterval(minutes) * 60, width: .abbreviated, locale: locale) }

    /// The choices of Time at stop, as minutes: 0 (the kind's own default), 15 min to 3 h, and the stored value when it is none of them.
    static func dwellChoices(for t: StopTiming) -> [Int] {
        var out = [0] + TripEditActions.dwellMinutes
        if !out.contains(t.dwellMinutes) { out.append(t.dwellMinutes); out.sort() }
        return out
    }

    /// 0 reads as the kind's own: "Until the window ends" for a light stop, "Overnight" for a lodging, "No set time" for a waypoint; the rest in the app's duration form.
    static func dwellName(minutes: Int, kind: StopKind, locale: Locale) -> String {
        guard minutes == 0 else { return minutesText(minutes, locale: locale) }
        switch kind {
        case .light: return Words.untilWindowEnds
        case .lodging: return Words.overnight
        case .waypoint: return Words.noSetTime
        }
    }

    /// The line under Time at stop: "Window ends at 8:07 AM" for a light stop, "Leave at 8:07 AM" for the others; nothing when the time is not known.
    static func readOnlyLine(for t: StopTiming, locale: Locale) -> String? {
        if t.kind == .light { return t.windowEnd.map { Words.windowEnds(at: TimeText.time($0, in: t.zone, locale: locale)) } }
        return t.leaveAt.map { Words.leaveAt(TimeText.time($0, in: t.zone, locale: locale)) }
    }

    // MARK: Arrive by: a clock time of the stop's own day, which the picker holds as a time of day in UTC so that no zone or daylight rule moves it.

    private static let utc = TimeZone(identifier: "UTC") ?? .gmt

    static func date(for time: LocalTime) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        return calendar.date(from: DateComponents(year: 2001, month: 1, day: 1, hour: time.hour, minute: time.minute)) ?? .distantPast
    }

    static func localTime(of date: Date) -> LocalTime {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return LocalTime(hour: parts.hour ?? 12, minute: parts.minute ?? 0)
    }
}
