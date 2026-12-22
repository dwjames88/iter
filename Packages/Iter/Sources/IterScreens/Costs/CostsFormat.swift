import Foundation
import IterCosts
import IterFeatures
import IterModel
import IterUI

/// Where the cost views turn time into words (DESIGN 6.1), with the kit's own formats: a clock time in its place's zone, with the zone's
/// abbreviation where that clock differs from the device's ("12:18 PM PDT") and the weekday where it falls on another date than its
/// pane's ("12:30 AM Sun"), and a duration in the short form ("5 h 3 min"). Money, prices, distances and fuel come from the models
/// already written (`CostsText`) and are passed on unchanged: a model's pair is drawn as the kit's pair, field for field.
enum CostsFormat {
    /// "12:18 PM PDT": the instant in its place's zone, the abbreviation added only when that zone's offset differs from the device's at
    /// that instant (offsets compared, not names, as `TimeText.clock`). On another date than `paneDay` the short weekday follows the time,
    /// before the zone ("12:30 AM Sun PDT"); more than 6 days away, the date (6.1 Time inside a day). "–" when there is no time yet.
    static func time(_ date: Date?, zone: TimeZone?, deviceZone: TimeZone, paneDay: LocalDay, today: LocalDay, locale: Locale) -> String {
        guard let date else { return CostsText.unknown }
        let place = zone ?? deviceZone, day = LocalDay(date, in: place), apart = abs(paneDay.days(until: day))
        guard apart > 0 else { return TimeText.clock(date, in: place, device: deviceZone, locale: locale) }
        let dayWord = apart <= 6 ? TimeText.weekday(day, locale: locale) : TimeText.dateLine(day, today: today, locale: locale)
        let abbreviation = place.secondsFromGMT(for: date) == deviceZone.secondsFromGMT(for: date)
            ? nil : TimeText.zoneAbbreviation(place, at: date, locale: locale)
        return CostsWords.timeOnAnotherDate(TimeText.time(date, in: place, locale: locale), dayWord, zone: abbreviation)
    }

    /// One leg's drive, or a limit: "5 h 3 min", "38 min", "8 h" (6.1 Duration); "–" while it is loading. The core's one text for a span
    /// of driving (`CostsText.drivingTotal`, a no-break space between figure and unit), so a leg, a limit and a day's sum read alike. A
    /// SUM of driving time (a day's, a trip's) is the model's own text (`DayCostValues.driving`, R13-1), passed on as it is.
    static func duration(minutes: Int?, locale: Locale) -> String {
        CostsText.drivingTotal(minutes: minutes, locale: locale)
    }

    /// The model's pair as the kit's: `CostPairValue` maps one to one onto `FactPairs.Fact`.
    static func fact(_ pair: CostPairValue) -> FactPairs.Fact {
        FactPairs.Fact(pair.label, pair.value, caption: pair.caption, captionIsAction: pair.captionIsAction, spoken: pair.spoken)
    }

    /// A wall time as set, "8:00 AM" ("08:00" on a 24-hour clock): a setting's time, which names no instant and no zone (a day start, a
    /// latest arrival). The same formatter as the pane's clock times, so the two can never disagree.
    static func wallTime(_ time: LocalTime, locale: Locale) -> String {
        let gmt = TimeZone(secondsFromGMT: 0)!
        return TimeText.time(Date(timeIntervalSinceReferenceDate: TimeInterval(time.minutesSinceMidnight * 60)), in: gmt, locale: locale)
    }

    /// One flag as the pane draws it: its role (a danger or warning StatusLabel, or the note with no role) and its words from the ONE
    /// composition every reader shares (`DayPaneFlag.shown` / `.spoken`, IterFeatures; Siri says the same), given the pane's own clock:
    /// `time` against the pane's day for a schedule instant, `wallTime` for a setting's time, so a 24-hour clock reads the same in a flag as
    /// in Leave and Arrive. The order is `DayPaneFlag.forDay`'s.
    static func flag(_ flag: DayPaneFlag, deviceZone: TimeZone, paneDay: LocalDay, today: LocalDay, locale: Locale) -> DayPaneValues.Flag {
        let role: StatusLabel.Role? = switch flag.role {
        case .danger: .danger
        case .warning: .warning
        case .note: nil
        }
        let instant: (Date, TimeZone) -> String = { time($0, zone: $1, deviceZone: deviceZone, paneDay: paneDay, today: today, locale: locale) }
        let wall: (LocalTime) -> String = { wallTime($0, locale: locale) }
        let shown = flag.shown(instant: instant, wallTime: wall, locale: locale)
        return DayPaneValues.Flag(role: role, title: shown.title, detail: shown.detail, spoken: flag.spoken(instant: instant, wallTime: wall))
    }

    /// One day's pane (DESIGN 2.5): the title, the route line, the eight pairs in 2.5's order, the gas line the model gives, and exactly the
    /// flags `DayPaneFlag.forDay` returns for the schedule's and the costs' together. `today` decides whether a date carries its year.
    static func dayPane(_ schedule: DayScheduleFacts, _ costs: DayCostValues, deviceZone: TimeZone, today: LocalDay,
                        locale: Locale) -> DayPaneValues {
        let number = (schedule.dayIndex + 1).formatted(.number.locale(locale))
        func clock(_ date: Date?, _ zone: TimeZone?) -> String {
            time(date, zone: zone, deviceZone: deviceZone, paneDay: schedule.date, today: today, locale: locale)
        }
        let leave = clock(schedule.leave, schedule.leaveZone), arrive = clock(schedule.arrive, schedule.arriveZone)
        let arriveLabel = schedule.arriveIsAbout ? CostsWords.arriveAbout : CostsWords.arrive
        let stops = schedule.stops.formatted(.number.locale(locale))
        let skipped = schedule.skipped > 0 ? CostsWords.skipped(schedule.skipped.formatted(.number.locale(locale))) : nil
        let ends = [schedule.routeFrom, schedule.routeTo].compactMap { $0 }

        // The day's flags in DESIGN 2.5's order, exactly as the one call returns them; the fuel range warnings join there once the
        // check gives them.
        let flags = DayPaneFlag.forDay(schedule, costs, fuelRange: []).map {
            flag($0, deviceZone: deviceZone, paneDay: schedule.date, today: today, locale: locale)
        }

        return DayPaneValues(
            dayIndex: schedule.dayIndex,
            title: CostsWords.dayTitle(number, TimeText.dateLine(schedule.date, today: today, locale: locale)),
            spoken: CostsWords.daySpoken(number, TimeText.longDay(schedule.date, locale: locale)),
            hint: CostsWords.showsDayInTrip(number),
            route: ends.count == 2 ? CostsWords.route(from: ends[0], to: ends[1]) : ends.first,
            facts: [
                FactPairs.Fact(CostsWords.leave, leave, spoken: spoken(CostsWords.leave, leave)),
                FactPairs.Fact(arriveLabel, arrive, spoken: spoken(arriveLabel, arrive)),
                FactPairs.Fact(CostsWords.driving, costs.driving,
                               spoken: CostsWords.pairSpoken(label: CostsWords.driving, value: costs.drivingSpoken, caption: nil)),
                FactPairs.Fact(CostsWords.distance, costs.distance,
                               spoken: CostsWords.pairSpoken(label: CostsWords.distance, value: costs.distanceSpoken, caption: nil)),
                FactPairs.Fact(CostsWords.stops, stops, caption: skipped, spoken: spoken(CostsWords.stops, stops, caption: skipped)),
                fact(costs.fuel), fact(costs.lodging), fact(costs.dayTotal),
            ],
            gasLine: costs.gasLine,
            flags: flags)
    }

    /// A pair's sentence with an unknown figure said as the app says it, "no data", never as a dash (DESIGN 9).
    private static func spoken(_ label: String, _ value: String, caption: String? = nil) -> String {
        CostsWords.pairSpoken(label: label, value: value == CostsText.unknown ? CostsWords.spokenUnknown : value, caption: caption)
    }
}

/// A Day pane as drawn (DESIGN 2.5), every string final: what `DayPane` shows and what a test reads.
struct DayPaneValues: Hashable, Identifiable {
    /// A line under the pairs: a `StatusLabel` in its role, or, with no role, "Drives estimated" in secondary text with no symbol.
    struct Flag: Hashable {
        var role: StatusLabel.Role?
        var title: String
        /// The one line under it ("Arrives 9:00 AM, after the 8:00 AM day start").
        var detail: String?
        /// The flag read as one sentence, its figures in words where they differ ("Over 8 hours of driving").
        var spoken: String
    }

    var dayIndex: Int
    /// "Day 2 · Sun, Jun 13".
    var title: String
    /// "Day 2, Sunday, June 13": the title as VoiceOver reads it, and Summary's pane button's label (DESIGN 9).
    var spoken: String
    /// "Shows Day 2 in the trip": Summary's pane button's hint, where it takes him (2.12).
    var hint: String
    /// "Lodge at Whitefish Lake → Spokane"; nil for a day with no stops.
    var route: String?
    /// Leave, Arrive (about), Driving, Distance / Stops, Fuel, Lodging, Day total.
    var facts: [FactPairs.Fact]
    /// Only where the trip's priced legs have more than one source (6.6, R7-2).
    var gasLine: GasLineValue?
    var flags: [Flag]

    var id: Int { dayIndex }

    /// Summary's pane button's value: the day's figures, each pair's sentence, then its flags, so
    /// one button still says what the pane shows.
    var spokenFigures: String {
        CostsWords.sentences(facts.map { $0.spoken ?? CostsWords.pairSpoken(label: $0.label, value: $0.value, caption: $0.caption) }
                             + flags.map(\.spoken))
    }
}

/// Words only the Day pane puts together, kept beside it; DESIGN 2.5, 6.1 and 9 give each.
extension CostsWords {
    /// "Day 2 · Sun, Jun 13".
    static func dayTitle(_ number: String, _ date: String) -> String { "Day \(number) · \(date)" }
    /// "Day 2, Sunday, June 13".
    static func daySpoken(_ number: String, _ date: String) -> String { "Day \(number), \(date)" }
    /// What VoiceOver says after Summary's Day pane button, where it takes him (2.12, 9): "Shows Day 2 in the trip".
    static func showsDayInTrip(_ number: String) -> String { "Shows Day \(number) in the trip" }
    /// What VoiceOver says after the Costs bar's two ways to Summary, its Summary row and "Gas prices  2 sources" (RUL R5).
    static let opensSummary = "Opens Summary"
    /// "Lodge at Whitefish Lake → Spokane".
    static func route(from: String, to: String) -> String { "\(from) → \(to)" }
    /// The Stops pair's caption, "1 skipped".
    static func skipped(_ count: String) -> String { "\(count) skipped" }
    /// "12:30 AM Sun", "12:30 AM Sun PDT": a time on another date than its pane's (6.1).
    static func timeOnAnotherDate(_ time: String, _ day: String, zone: String?) -> String {
        [time, day, zone].compactMap { $0 }.joined(separator: " ")
    }
    /// Sentences read one after another: "Leave, 8:00 AM. Arrive about, 12:18 PM PDT".
    static func sentences(_ parts: [String]) -> String { parts.joined(separator: ". ") }
}
