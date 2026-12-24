import IterFeatures
import IterModel
import IterUI
import SwiftUI

/// A row named on its leading edge with a few choices: all on show as a segmented control beside the name where the row has the room (the
/// Mac's 520-pt sheet, an iPad), else a menu showing the choice made (an iPhone's width, large text sizes), as frame 19 draws them; never
/// segments stacked under the name, which pushed Your price below the first screen. The picker carries the row's name
/// for VoiceOver; the drawn name is hidden from it so it is read once.
struct ChoiceRow<Choices: View>: View {
    let title: String
    let choices: Choices

    init(title: String, @ViewBuilder choices: () -> Choices) {
        self.title = title
        self.choices = choices()
    }

    var body: some View {
        // The segments are rigid, so `ViewThatFits` passes over them when they do not fit; the menu always fits.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: IterSpace.md) {
                name
                Spacer(minLength: IterSpace.md)
                choices.pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            LabeledContent { choices.pickerStyle(.menu).labelsHidden() } label: { name }
        }
    }

    private var name: some View { Text(title).accessibilityHidden(true) }
}

/// A switch and, while it is on, its time (2.13 Latest arrival, "Toggle and a time"); a day's own start is the same row, reading "Trip
/// default" while it is off. Its parts report "time" and "default" under the caller's probe prefix.
struct SwitchedTimeRow: View {
    let title: String
    let time: LocalTime?
    let whenOff: String?
    let turn: @MainActor @Sendable (Bool) -> Void
    let set: @MainActor @Sendable (LocalTime) -> Void

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: IterSpace.sm) {
                if let time {
                    DatePicker(title, selection: SettingsClock.date(of: time, set: set), displayedComponents: .hourAndMinute)
                        .datePickerStyle(.compact)
                        .labelsHidden()
                        .environment(\.timeZone, SettingsClock.utc)
                        .iterProbe("time")
                } else if let whenOff {
                    Text(whenOff).iterProbe("default")
                }
                Toggle(title, isOn: Binding(get: { time != nil }, set: { turn($0) })).labelsHidden().toggleStyle(.switch)
            }
        }
        .frame(minHeight: IterSize.hitTargetPlatform)
    }
}

/// "Different start on a day", pushed on Trip Settings' stack (2.13, frame 19's one row with a chevron): each day of the trip, its own
/// start or "Trip default", turned on at the trip's start. Writes go to the draft; Done writes them with the rest.
struct DayStartsPage: View {
    let model: TripSettingsModel
    @Environment(\.locale) private var locale

    var body: some View {
        let v = model.values
        Form {
            Section {
                ForEach(0..<v.dayCount, id: \.self) { day in
                    SwitchedTimeRow(title: TripBuilderText.dayName(index: day, locale: locale), time: v.overrides[day], whenOff: CostsWords.tripDefault,
                                    turn: { model.setDayStart(onDay: day, to: $0 ? v.dayStart : nil) },
                                    set: { model.setDayStart(onDay: day, to: $0) })
                        .environment(\.iterProbePrefix, "settings.day.\(day).")
                        .iterProbe("settings.day.\(day)")
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(CostsWords.differentStartRow)
    }
}

/// A day or a time of day as the system's pickers take them: a `Date` read in UTC, as Change Dates and a stop's arrival field do
/// (`Sheets.swift`, `ArrivalField`), so neither the device's zone nor a daylight-saving change moves it.
enum SettingsClock {
    static let utc = TimeZone(identifier: "UTC") ?? .gmt

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        return calendar
    }()

    static func date(_ time: LocalTime) -> Date {
        calendar.date(from: DateComponents(year: 2001, month: 1, day: 1, hour: time.hour, minute: time.minute)) ?? .distantPast
    }

    static func time(_ date: Date) -> LocalTime {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return LocalTime(hour: parts.hour ?? 0, minute: parts.minute ?? 0)
    }

    @MainActor static func date(of time: LocalTime, set: @escaping @MainActor @Sendable (LocalTime) -> Void) -> Binding<Date> {
        Binding(get: { date(time) }, set: { set(Self.time($0)) })
    }

    @MainActor static func date(of day: LocalDay, set: @escaping @MainActor @Sendable (LocalDay) -> Void) -> Binding<Date> {
        Binding(get: { day.noon(in: utc) }, set: { set(LocalDay($0, in: utc)) })
    }
}
