import Foundation
import IterFeatures
import IterUI
import SwiftUI

/// Go's strip of the next four hours under Light here's light bar (DESIGN 4.6, 7.1): for each hour its time, cloud glyph and temperature,
/// in equal columns, as many as `columns(from:at:zone:locale:)` gives (one to four). The columns are Hour by hour's own
/// (`HourByHourColumn`, module 7): one reading of the hours, so a column here and the same hour on the place card never differ.
/// Module 7's wind is not part of the strip (4.6 names three things). Each column has a fixed quarter of the width, from the leading edge,
/// whatever the count: with one to three hours left the empty quarters stay empty, so an hour never moves or stretches and a lone "11:00 PM"
/// stands where the first column always stands.
struct LightHereHours: View {
    let columns: [HourByHourColumn]

    var body: some View {
        HStack(alignment: .top, spacing: IterSpace.xs) {
            ForEach(0..<Self.count, id: \.self) { slot in
                if slot < columns.count {
                    let column = columns[slot]
                    VStack(spacing: IterSpace.xs) {
                        Text(column.time).font(IterFont.caption).foregroundStyle(IterText.secondary)
                        Image(systemName: column.symbol).font(IterFont.subheadline).foregroundStyle(IterText.primary).accessibilityHidden(true)
                        Text(column.temperature).font(IterFont.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(IterText.primary)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                    .iterProbe("go.lightHere.hour.\(slot)")
                } else {
                    Color.clear.frame(height: 0).frame(maxWidth: .infinity).accessibilityHidden(true)
                }
            }
        }
    }
}

extension LightHereHours {
    /// The most columns the strip shows (4.6, 7.1: "the next four hours").
    nonisolated static let count = 4

    /// The strip's rule: `available` is the hours there are from now, in order (today the conditions' own hours, which are
    /// the selected day's; or `ConditionsModel.hours(from:)`, which runs on into the next day when that day is held). The strip
    /// starts at the hour `now` is in and takes the hours that follow it one after another, up to four, each as module 7 makes it. It is
    /// never drawn empty, padded or for another day: nil (no strip; Light here shows its headline lines alone) when the hour `now` is in is
    /// not among them, which is so on a selected day that is not today, past the data's last hour, or after midnight on yesterday's list;
    /// one to three columns when the data ends sooner; and it stops at a gap rather than show a later hour as the next.
    static func columns(from available: [HourRow], at now: Date, zone: TimeZone, locale: Locale) -> [HourByHourColumn]? {
        let hour: TimeInterval = 3600
        guard let start = available.firstIndex(where: { $0.time <= now && now < $0.time.addingTimeInterval(hour) }) else { return nil }
        var rows = [available[start]]
        for row in available.dropFirst(start + 1) {
            guard rows.count < count, row.time == rows[rows.count - 1].time.addingTimeInterval(hour) else { break }
            rows.append(row)
        }
        return rows.map { HourByHourColumn($0, zone: zone, locale: locale) }
    }
}

extension LightHereView where Hours == LightHereHours? {
    /// Go's form (7.1) with its strip of the next hours when there is one: `hours` is `LightHereHours.columns(from:at:zone:locale:)`'s
    /// answer, and nil draws no strip.
    init(_ light: NextLightValues, place: String?, hours: [HourByHourColumn]?) {
        self.init(light, place: place, form: .go) {
            if let hours { LightHereHours(columns: hours) }
        }
    }
}

#Preview("Go with the next four hours") {
    LightHereHoursPreview()
}

/// Mesa Arch of the conditions fixture at 6:00 AM (`ConditionsFixtures`): the sunrise window ahead and the hours from 6 AM.
@MainActor
private struct LightHereHoursPreview: View {
    @State private var conditions: ConditionsModel?
    @Environment(\.locale) private var locale

    var body: some View {
        Group {
            if let conditions {
                let now = ConditionsFixtures.now, zone = conditions.place.timeZone
                LightHereView(NextLightValues(conditions: conditions, now: now, locale: locale, isNarrow: false, isSample: false),
                              place: conditions.place.name, hours: LightHereHours.columns(from: conditions.hours, at: now, zone: zone, locale: locale))
            }
        }
        .padding()
        .frame(width: 440)
        .task {
            let feed = FakeConditionsFeed(), day = ConditionsFixtures.today
            feed.set(.ready(ConditionsFixtures.report(day: day)), day: day)
            let model = ConditionsModel(place: ConditionsFixtures.place, feed: feed, now: { ConditionsFixtures.now })
            model.start()
            conditions = model
        }
    }
}
