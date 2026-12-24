import Foundation
import IterCosts
import IterModel

/// Every sentence Siri says for Iter (WP9, brief 3.3), one function each: the voice core's one words file. Each figure is spoken through
/// the house's own spoken function, so Siri and VoiceOver say it one way: money `CostsWords.spokenMoney`, a price `spokenPrice`
/// (R12-8), a distance `spokenDistance` in tenths, a leg's or a dwell's duration `spokenDuration`, a sum of driving time
/// `CostsText.drivingTotalSpoken` (R13-1), nights `CostsText.nights`, and a day's flags in `DayPaneFlag.forDay`'s order through the
/// one composition the Day pane uses, `DayPaneFlag.spoken(instant:wallTime:)`. The dialog is the spoken form because it is what is heard hands-free; the snippet beside it keeps
/// the display forms ("$48.64"). One rule for every sentence (the lead, 07:00Z): Siri says what the screen shows, in spoken form, and
/// adds no qualifier of its own; "about" only where that screen shows "about" (a forward-timed arrival, an estimated detour). The only
/// figures worded here are a clock time and a date, because IterUI's `TimeText` cannot be reached
/// from IterFeatures; they use the API it uses (DESIGN 6.1). English, as every word list of ours is.
public enum VoiceText {
    // MARK: What Siri asks

    public static let whichTrip = "Which trip?"
    public static let whichPlace = "Which place?"
    public static let whatPricePerGallon = "What price per gallon?"
    public static let describeTheTrip = "Describe the trip."
    /// After a confirmed addition (row 5).
    public static let added = "Added."
    /// Row 5 with no trip under way.
    public static let noTripToAddTo = "There is no trip to add to today."

    /// "Which Whitefish?": the follow-up when several places answer to his word.
    public static func which(_ name: String) -> String { "Which \(name)?" }

    /// A trip in a "Which trip?" list: "Montana Loop", "June 12 to 13".
    public static func tripChoice(_ trip: TripSummaryFacts, context: VoiceContext) -> VoiceChoice {
        VoiceChoice(title: trip.name, subtitle: dateRange(trip.startDay, trip.endDay, context: context))
    }

    /// A place in a "Which Whitefish?" list (3.3 row 5): "Whitefish", "Montana, on Day 2's route, about 14 minutes more". The detour is the
    /// find-stops core's own spoken figure line, handed in (`AddStopCandidate.figureLine`), and left out when none is.
    public static func placeChoice(_ place: AddStopCandidate) -> VoiceChoice {
        let route = "on \(dayName(place.dayIndex))'s route"
        return VoiceChoice(title: place.name, subtitle: [place.locality, route, place.figureLine.isEmpty ? nil : place.figureLine]
            .compactMap { $0 }.joined(separator: ", "))
    }

    // MARK: When nothing answers

    /// Rows 1 to 3 with no trip under way: "No trip is under way. Your next trip, Montana Loop, starts Saturday, June 12."; "You have no
    /// trips in Iter."; with every trip behind him, "No trip is under way, and none is coming up."
    public static func empty(_ empty: VoiceEmpty, context: VoiceContext) -> String {
        switch empty {
        case .noTrips: "You have no trips in Iter."
        case .noneComing: "No trip is under way, and none is coming up."
        case .notUnderWay(let next): "No trip is under way. Your next trip, \(next.name), starts \(longDay(next.startDay, context))."
        case .noTripHoldsDay(let day): "None of your trips under way has a day \(dayWord(day))."
        }
    }

    /// Row 2 outside the trip: "Montana Loop has no day the day after tomorrow; it ends Sunday, June 13." ("it ends today" on the trip's last
    /// day; "it ended" once it has; "it starts" before).
    public static func noDay(_ trip: TripSummaryFacts, day: RelativeDay, _ resolution: DayResolution, context: VoiceContext) -> String {
        let lead = "\(trip.name) has no day \(dayWord(day))"
        switch resolution {
        case .beforeTrip(let starts): return "\(lead); it starts \(longDay(starts, context))."
        case .afterTrip(let ends) where ends == context.today: return "\(lead); it ends today."
        case .afterTrip(let ends): return "\(lead); it \(ends < context.today ? "ended" : "ends") \(longDay(ends, context))."
        case .day: return "\(lead)."
        }
    }

    /// Row 1 after today's last stop: "Montana Loop has no more stops today."
    public static func noMoreStopsToday(_ tripName: String) -> String { "\(tripName) has no more stops today." }

    /// Row 1 when no stop of today has a time: "Today's stops on Montana Loop have no times yet."
    public static func noTimesToday(_ tripName: String) -> String { "Today's stops on \(tripName) have no times yet." }

    /// Row 5 when nothing answers his word: "Nothing called Whitefish was found near today's route."
    public static func nothingFound(named name: String) -> String { "Nothing called \(name) was found near today's route." }

    /// Row 5 when nothing of a kind lies along the rest of the day: "No fuel stops were found along the rest of today's route."
    public static func nothingFound(_ role: StopRole) -> String {
        let what = switch role {
        case .photo: "photo spots"
        case .sight: "sights"
        case .food: "places to eat"
        case .fuel: "fuel stops"
        case .charge: "charging stops"
        case .rest: "rest stops"
        case .waypoint: "places"
        case .lodging: "places to stay"
        }
        return "No \(what) were found along the rest of today's route."
    }

    // MARK: Answers

    /// Row 1: "Leave Logan Pass by 1:45 PM for Lodge at Whitefish Lake: 1 hour 29 minutes, 58.4 miles, arrive about 3:14 PM." The figures
    /// as the timeline's Drive row shows them ("1 h 29 min · 58.4 mi", its basis "Estimated" trailing, DESIGN 4.4): an estimate keeps them
    /// plain and adds the screen's own word, "The drive is estimated." (R11-9). "about" only on a time the screen shows with it (a
    /// forward-timed arrival). On the road: "Driving to Spokane: arrive about 12:18 PM Pacific Time."
    public static func nextMove(_ facts: NextMoveFacts, context: VoiceContext) -> String {
        let estimated = facts.isEstimate ? "The drive is estimated" : nil
        let arrive = facts.arrive.map { "arrive \(time($0, on: context.today, context: context))" }
        if facts.onTheRoad {
            return sentences([["Driving to \(facts.to)", arrive].compactMap { $0 }.joined(separator: ": "), estimated])
        }
        let head = if let from = facts.from, let leave = facts.leave {
            "Leave \(from) \(facts.leaveWord == .by ? "by" : "at") \(time(leave, on: context.today, context: context)) for \(facts.to)"
        } else if let from = facts.from {
            "Drive from \(from) to \(facts.to)"
        } else {
            "Next is \(facts.to)"
        }
        let duration = facts.driveMinutes.map { CostsWords.spokenDuration(minutes: $0) }
        let distance = facts.distance.flatMap { spoken($0, context) }
        let figures = ([duration, distance, arrive] as [String?]).compactMap { $0 }
        return sentences([figures.isEmpty ? head : "\(head): \(figures.joined(separator: ", "))", estimated])
    }

    /// Row 2: "Tomorrow, Sunday, June 13: 5 hours 3 minutes of driving, 267.8 miles, 3 stops. Leave Lodge at Whitefish Lake at 8:00 AM,
    /// arrive Spokane about 12:18 PM Pacific Time. Fuel, 26 dollars 2 cents, 8.4 gallons." The day's flags follow the route, in DESIGN
    /// 2.5's order, one sentence each, the range warnings among them; with drives estimated, "Drives estimated." in its place among them and
    /// no qualifier on a figure. Every figure is the Day pane's own pair as the pane reads it, not worked here (REVIEW-11 C1, C2): the
    /// Driving (`DayCostValues.drivingSpoken`, "0 minutes" for a day with none), the Distance (`distanceSpoken`, only in the request's unit),
    /// the Stops pair with its "1 skipped" and the Fuel pair. A pair the pane shows as "–" is left out.
    public static func dayDrive(_ facts: DayDriveFacts, context: VoiceContext) -> String {
        let day = facts.schedule, costs = facts.costs
        let driving = costs.drivingMinutes == nil ? nil : "\(costs.drivingSpoken) of driving"
        // The model writes its Distance in its own unit; another unit than the request's is never said as if it were the request's.
        let distance = costs.distance == CostsText.unknown || facts.unit != context.unit ? nil : costs.distanceSpoken
        let figures = ([driving, distance, stops(day.stops, skipped: day.skipped)] as [String?]).compactMap { $0 }
        let leave = day.routeFrom.flatMap { from in
            day.leave.map { "Leave \(from) at \(clock($0, zone: day.leaveZone ?? context.zone, on: day.date, context))" }
        }
        let arrive = day.routeTo.flatMap { to in
            day.arrive.map {
                "\(leave == nil ? "Arrive" : "arrive") \(to) \(day.arriveIsAbout ? "about " : "")\(clock($0, zone: day.arriveZone ?? context.zone, on: day.date, context))"
            }
        }
        var parts: [String?] = ["\(dayTitle(facts.day)), \(longDay(day.date, context)): \(figures.joined(separator: ", "))",
                                [leave, arrive].compactMap { $0 }.joined(separator: ", ")]
        parts += facts.flags.map { flagSpoken($0, on: day.date, context) }
        parts.append(shown(facts.costs.fuel))
        return sentences(parts)
    }

    /// Row 3: "Tonight: Lodge at Whitefish Lake. 1 night, 189 dollars. It is 58.4 miles from Logan Pass, 1 hour 29 minutes of driving." An
    /// estimate: its figures plain, then the screen's word, "It is 52 minutes from here. The drive is estimated." No stay on a night before the last day: "No place to stay tonight on
    /// Montana Loop." The last day with no stay, the trip's normal end: "Montana Loop ends today, with no stay tonight." Never a
    /// confirmation number, a link or notes: `TonightFacts` has no field for one.
    public static func tonight(_ facts: TonightFacts, context: VoiceContext) -> String {
        switch facts.night {
        case .tripEnds:
            return "\(facts.tripName) ends today, with no stay tonight."
        case .noStay:
            return "No place to stay tonight on \(facts.tripName)."
        case .stay(let stay):
            let price = stay.totalCents.map { CostsWords.spokenMoney(cents: $0) } ?? CostsWords.noPrice
            let remaining = facts.remaining.flatMap { drive -> String? in
                guard drive.minutes > 0 else { return nil }
                let from = "from \(placeName(drive.from))", minutes = CostsText.drivingTotalSpoken(minutes: drive.minutes)
                guard let distance = drive.distance.flatMap({ spoken($0, context) }) else { return "It is \(minutes) \(from)" }
                return "It is \(distance) \(from), \(minutes) of driving"
            }
            let estimated = facts.remaining.map { $0.isEstimate && $0.minutes > 0 } == true ? "The drive is estimated" : nil
            return sentences(["Tonight: \(stay.name)", "\(CostsText.nights(stay.nights)), \(price)", remaining, estimated])
        }
    }

    /// Row 4: "Montana Loop, June 12 to 13: 2 days, 1 night, 501.2 miles, 10 hours 17 minutes of driving. Fuel, 48 dollars 64 cents, 15.7
    /// gallons. Lodging, 189 dollars, 1 night. Total, 237 dollars 64 cents." The money is the Costs bar's own pairs as VoiceOver reads them,
    /// so Siri says what the screen shows: a "–" with nothing under it but an action is left out, one with a caption is said as the screen
    /// reads it, and with no vehicle the Total keeps its caption ("Total, 189 dollars, lodging only"). Canyon Country (no vehicle, no stay
    /// priced): "Canyon Country, December 8 to 11: 4 days, 3 nights, 432.7 miles, 9 hours 55 minutes of driving. Drives estimated.
    /// Lodging, no data, 2 nights, 2 unpriced."
    public static func tripSummary(_ facts: TripTotalsFacts, context: VoiceContext) -> String {
        let trip = facts.trip, estimated = facts.drivesEstimated
        // The header shows the trip's distance whether its drives are estimated or not, so it is said as shown (B1 of REVIEW-TC10A, its
        // second look): the estimate is carried by the note alone, as the header's readiness line carries it (DESIGN 2.5 header).
        let distance = facts.distance.flatMap { spoken($0, context) }
        let figures = ([days(trip.dayCount), CostsText.nights(facts.nights), distance, facts.drivingMinutes.map { driving($0) }]
                       as [String?]).compactMap { $0 }
        return sentences(["\(trip.name), \(dateRange(trip.startDay, trip.endDay, context: context)): \(figures.joined(separator: ", "))",
                          estimated ? CostsWords.drivesEstimatedNoteSpoken(fuelRangeNotChecked: false) : nil]
                         + facts.money.map(shown))
    }

    /// Row 5's confirmation, before anything is written (section 5): the question, then the find-stops core's own spoken lines, verbatim and
    /// in the core's order (REVIEW-11 A3, rule 2): "Add Whitefish to Day 2, between Libby and Sandpoint? 9 minutes more, 4.4 miles more.
    /// Sunday ends 54 minutes later. Sunday's driving: 5 hours 12 minutes, was 5 hours 3 minutes." The effect is worded by the core and by
    /// nothing here: a stop that no longer fits, the detour (the first line), a moved start or end, each day's driving, "Drives estimated"
    /// first among the notes and the not-a-refill sentence last (`AddStopFacts`). An empty list adds no sentence.
    public static func addStopConfirmation(_ facts: AddStopFacts, context: VoiceContext) -> String {
        let day = dayName(facts.dayIndex)
        let position = switch (facts.after, facts.before) {
        case let (after?, before?): ", between \(after) and \(before)"
        case let (nil, before?): ", before \(before)"
        case let (after?, nil): ", after \(after)"
        case (nil, nil): ""
        }
        return sentences((["Add \(facts.placeName) to \(day)\(position)?"] + facts.effectLines + facts.effectRemarks) as [String?])
    }

    /// Row 6's answer to his price, before anything is written. Both figures: "Set Montana Loop's gas price to 3 dollars 19.9 cents per
    /// gallon? Fuel becomes 50 dollars 23 cents instead of 48 dollars 64 cents." ("instead of" dropped when equal). No figure now (an
    /// average not answered): "…? Fuel becomes 50 dollars 23 cents." No figure after either (no vehicle; a drive still loading): what the
    /// bar would read, "…? Fuel would show no data." Refused: `priceRefused`, "Enter a price from 50 cents per gallon to 20 dollars per
    /// gallon.", and nothing is asked (`asksToConfirm` false). No price read and none refused: "What price per gallon?" again.
    /// An electric trip has one price, per kilowatt hour, and nothing gas-shaped: "Montana Loop's vehicle is electric; there is no gas
    /// price to set." and nothing is asked.
    public static func gasPriceConfirmation(_ facts: GasPriceFacts) -> String {
        if facts.isElectric { return gasPriceElectric(tripName: facts.tripName) }
        if facts.result.message != nil { return priceRefused(.gallons) }
        guard let milli = facts.milli else { return whatPricePerGallon }
        let question = "Set \(facts.tripName)'s gas price to \(CostsWords.spokenPrice(milli: milli, unit: .gallons))?"
        guard let new = facts.newFuelCents else { return "\(question) Fuel would show \(CostsWords.spokenUnknown)." }
        let was = facts.oldFuelCents.flatMap { $0 == new ? nil : " instead of \(CostsWords.spokenMoney(cents: $0))" } ?? ""
        return "\(question) Fuel becomes \(CostsWords.spokenMoney(cents: new))\(was)."
    }

    /// A refused price, spoken from the field's own limits in the one spoken form (R12-8): "Enter a price from 50 cents per gallon to 20
    /// dollars per gallon." The snippet may show the field's message ("Enter a price from $0.500 to $20.000") as it is.
    public static func priceRefused(_ unit: EnergyUnit) -> String {
        let range = CostsText.priceRange(unit)
        return "Enter a price from \(CostsWords.spokenPrice(milli: range.lowerBound, unit: unit)) to \(CostsWords.spokenPrice(milli: range.upperBound, unit: unit))."
    }

    /// Row 6 once written: "Gas is now 3 dollars 19.9 cents per gallon for Montana Loop. Fuel 50 dollars 23 cents."
    public static func gasPriceSet(_ facts: GasPriceFacts) -> String {
        sentences([facts.milli.map { "Gas is now \(CostsWords.spokenPrice(milli: $0, unit: .gallons)) for \(facts.tripName)" },
                   facts.newFuelCents.map { "Fuel \(CostsWords.spokenMoney(cents: $0))" }])
    }

    /// Row 6 for an electric vehicle: "Montana Loop's vehicle is electric; there is no gas price to set."
    public static func gasPriceElectric(tripName: String) -> String { "\(tripName)'s vehicle is electric; there is no gas price to set." }

    /// Row 8: "Saved a spot at 48.4111, −114.3376.", the coordinates as IterUI's `NumberText.coordinates` writes them (the intent has it;
    /// this module cannot reach it). No geocoder name (R12-7, W11).
    public static func savedSpot(coordinates: String) -> String { "Saved a spot at \(coordinates)." }

    // MARK: Words for a day

    /// The asked day inside a sentence: "today", "tomorrow", "the day after tomorrow" (also the static enum's spoken values).
    public static func dayWord(_ day: RelativeDay) -> String {
        switch day {
        case .today: "today"
        case .tomorrow: "tomorrow"
        case .dayAfter: "the day after tomorrow"
        }
    }

    /// "Day 2", from the day's index.
    static func dayName(_ index: Int) -> String { "Day \(index + 1)" }

    // MARK: The ten App Shortcuts (W11: no phrase carries his data; `day` and `kind` are static lists)

    /// The phrases TC10d's `AppShortcutsProvider` declares, word for word: "${applicationName}" is `\(.applicationName)`, "${day}" is
    /// `\(.$day)`, "${kind}" is `\(.$kind)`. A trip, a place or a price is asked after the phrase ("Which trip?", "Which place?",
    /// "What price per gallon?").
    public static let shortcuts: [VoiceShortcut] = [
        VoiceShortcut(.nextMove, ["What's my next stop in ${applicationName}", "What's next in ${applicationName}"]),
        VoiceShortcut(.dayDrive, ["How long is tomorrow's drive in ${applicationName}", "How long is the drive ${day} in ${applicationName}"]),
        VoiceShortcut(.tonight, ["Where am I staying tonight in ${applicationName}", "How far is tonight's stay in ${applicationName}"]),
        VoiceShortcut(.tripSummary, ["Summarize my trip in ${applicationName}"]),
        VoiceShortcut(.addStop, ["Add a stop to my trip in ${applicationName}", "Add a ${kind} stop in ${applicationName}"]),
        VoiceShortcut(.setGasPrice, ["Set the gas price in ${applicationName}"]),
        VoiceShortcut(.light, ["What's the light like in ${applicationName}", "When is golden hour in ${applicationName}"]),
        VoiceShortcut(.saveSpot, ["Save this spot in ${applicationName}"]),
        VoiceShortcut(.openTrip, ["Open my trip in ${applicationName}"]),
        VoiceShortcut(.planTrip, ["Plan a trip in ${applicationName}"]),
    ]

    // MARK: Words a sentence written outside this core may call (the lead, 05:58Z: the Light answer, beside its derivation)

    /// A clock time as said, returned for another module's sentence too (tc10-light calls it): "1:45 PM"; "12:18 PM Pacific Time" when its
    /// zone's offset differs from the device's (`context.zone`) at that instant and `namesZone` (6.1: offsets compared; the zone's generic
    /// name, where "PDT" would be spelled out letter by letter); "12:30 AM Sunday", the weekday in full, when the instant falls on another
    /// date than `day` in `zone` (nil `day`: never a weekday); "21:31" on a 24-hour clock, as `TimeText.time` reads the locale. Shaped to be
    /// the caller's clock for a flag: `{ VoiceText.clock($0, zone: $1, on: day, context) }`. Pinned by `theClockOthersSpeakWithIsPinned`.
    public static func clock(_ instant: Date, zone: TimeZone, on day: LocalDay?, _ context: VoiceContext, namesZone: Bool = true) -> String {
        let weekday = day.flatMap { LocalDay(instant, in: zone) == $0 ? nil : instant.formatted(style(context.locale, zone).weekday(.wide)) }
        let zoneName = namesZone && zone.secondsFromGMT(for: instant) != context.zone.secondsFromGMT(for: instant)
            ? zone.localizedName(for: .generic, locale: context.locale) : nil
        return [hourMinute(instant, zone, context.locale), weekday, zoneName].compactMap { $0 }.joined(separator: " ")
    }

    /// `clock`, with "about" before an estimate: "about 3:14 PM".
    public static func time(_ time: VoiceTime, on day: LocalDay?, context: VoiceContext) -> String {
        (time.isAbout ? "about " : "") + clock(time.instant, zone: time.zone, on: day, context)
    }

    /// Two clock times in one zone: "8:52 to 9:31 PM" (the first without its AM or PM when both share it on one date); "11:45 AM to
    /// 1:45 PM"; "3:14 PM to 12:30 AM Sunday" across midnight; the zone named once, at the end, when it differs from the device's ("12:45
    /// to 2:14 PM Pacific Time"); "20:52 to 21:31" on a 24-hour clock.
    public static func span(from start: Date, to end: Date, zone: TimeZone, on day: LocalDay?, context: VoiceContext) -> String {
        let calendar = gregorian(zone)
        let first: String
        if calendar.isDate(start, inSameDayAs: end) {
            let sameHalf = (calendar.component(.hour, from: start) < 12) == (calendar.component(.hour, from: end) < 12)
            first = sameHalf && twelveHour(context.locale)
                ? start.formatted(style(context.locale, zone).hour(.defaultDigits(amPM: .omitted)).minute(.twoDigits))
                : hourMinute(start, zone, context.locale)
        } else {
            first = clock(start, zone: zone, on: day, context, namesZone: false)
        }
        return "\(first) to \(clock(end, zone: zone, on: day, context))"
    }

    /// A setting's wall time, printed as set with no zone (R14-2): "8:00 AM", "10:00 PM"; "08:00" on a 24-hour clock.
    public static func wallClock(_ time: LocalTime, context: VoiceContext) -> String {
        hourMinute(LocalDay(year: 2001, month: 1, day: 1).at(hour: time.hour, minute: time.minute, in: .gmt), .gmt, context.locale)
    }

    /// A date as said, returned for another module's sentence too (tc10-light calls it): "Sunday, June 13", the weekday and month in full
    /// (6.1 Date), with ", 2027" only when its year is not `context.today`'s. Pinned by `theLongDayOthersSpeakWithIsPinned`.
    public static func longDay(_ day: LocalDay, _ context: VoiceContext) -> String {
        let base = style(context.locale, .gmt).weekday(.wide).month(.wide).day()
        return day.noon(in: .gmt).formatted(day.year == context.today.year ? base : base.year())
    }

    /// "June 12 to 13", "June 30 to July 2", "December 30, 2026 to January 2, 2027" (6.1 Date range, spoken); one day, "June 12".
    public static func dateRange(_ first: LocalDay, _ last: LocalDay, context: VoiceContext) -> String {
        let years = first.year != context.today.year || last.year != context.today.year
        let base = style(context.locale, .gmt).month(.wide).day()
        let text = { (day: LocalDay) in day.noon(in: .gmt).formatted(years ? base.year() : base) }
        if first == last { return text(first) }
        if !years, first.month == last.month { return "\(text(first)) to \(last.day)" }
        return "\(text(first)) to \(text(last))"
    }

    /// The asked day opening a sentence: "Today", "Tomorrow", "The day after tomorrow" (`dayWord` inside one).
    public static func dayTitle(_ day: RelativeDay) -> String {
        switch day {
        case .today: "Today"
        case .tomorrow: "Tomorrow"
        case .dayAfter: "The day after tomorrow"
        }
    }

    /// A place as said: its name as written, trimmed; "here" for none (his own position), as in "It is about 52 minutes from here".
    public static func placeName(_ name: String?) -> String {
        trimmed(name) ?? "here"
    }

    /// "at Logan Pass"; "here" for none: "Golden hour at Logan Pass", "Golden hour here".
    public static func atPlace(_ name: String?) -> String {
        trimmed(name).map { "at \($0)" } ?? "here"
    }

    /// Sentences as said, returned for another module's answer too (tc10-light calls it): the parts in order, nil and empty ones left out,
    /// each closed with a full stop unless it already ends with ".", "?" or "!", joined by one space. Pinned by
    /// `theSentencesOthersSpeakWithArePinned`.
    public static func sentences(_ parts: [String?]) -> String {
        parts.compactMap { $0 }.filter { !$0.isEmpty }
            .map { part in part.last.map { ".?!".contains($0) } == true ? part : part + "." }
            .joined(separator: " ")
    }

    // MARK: Pieces

    /// One of a day's flags as a sentence: the one composition the Day pane uses too (`DayPaneFlag.spoken(instant:wallTime:)`, tc3e), with
    /// this file's clock for a schedule time and its wall clock for a setting's time. No word of its own.
    static func flagSpoken(_ flag: DayPaneFlag, on day: LocalDay, _ context: VoiceContext) -> String {
        flag.spoken(instant: { clock($0, zone: $1, on: day, context) }, wallTime: { wallClock($0, context: context) })
    }

    /// A pair as the screen's VoiceOver reads it ("Fuel, 26 dollars 2 cents, 8.4 gallons"). A pair the screen shows as "–" is left out only
    /// when nothing stands under it but an action: one with a caption that says what is missing is said whole, as the screen reads it
    /// ("Lodging, no data, 1 night, 1 unpriced"), so a Total without that stay never sounds complete (S3 of REVIEW-TC10A).
    static func shown(_ pair: CostPairValue) -> String? {
        pair.value == CostsText.unknown && (pair.caption == nil || pair.captionIsAction) ? nil : pair.spoken
    }

    /// A distance in the request's unit: the one place a `VoiceDistance` becomes words. A figure of zero or less is never spoken (nil), as the
    /// find-stops core's own line leaves it out (`AlongWords.figureLineSpoken`): a minus sign is never said, and no "0.0 miles" stands for
    /// "no distance" (REVIEW-11 A2).
    private static func spoken(_ distance: VoiceDistance, _ context: VoiceContext) -> String? {
        let tenths = distance.tenths(in: context.unit)
        return tenths > 0 ? CostsWords.spokenDistance(tenths: tenths, unit: context.unit) : nil
    }

    private static func trimmed(_ name: String?) -> String? {
        name.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
    }

    private static func driving(_ minutes: Int) -> String {
        minutes == 0 ? "no driving" : "\(CostsText.drivingTotalSpoken(minutes: minutes)) of driving"
    }

    /// The day's Stops pair as the pane reads it, "Stops, 3, 1 skipped", in a sentence: "3 stops, 1 skipped"; "1 stop"; "0 stops, 2 skipped". The
    /// count is the pane's own Stops value and the caption its own (`CostsFormat.dayPane`; cross-checked by `TripAIVoiceCrossChecks`).
    public static func stops(_ count: Int, skipped: Int) -> String {
        "\(count) \(count == 1 ? "stop" : "stops")" + (skipped > 0 ? ", \(skipped) skipped" : "")
    }

    private static func days(_ count: Int) -> String { "\(count) \(count == 1 ? "day" : "days")" }

    private static func twelveHour(_ locale: Locale) -> Bool {
        locale.hourCycle == .zeroToEleven || locale.hourCycle == .oneToTwelve
    }

    private static func hourMinute(_ instant: Date, _ zone: TimeZone, _ locale: Locale) -> String {
        twelveHour(locale)
            ? instant.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: gregorian(zone), timeZone: zone))
            : instant.formatted(style(locale, zone).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
    }

    private static func style(_ locale: Locale, _ zone: TimeZone) -> Date.FormatStyle {
        Date.FormatStyle(locale: locale, calendar: gregorian(zone), timeZone: zone)
    }

    private static func gregorian(_ zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }
}
