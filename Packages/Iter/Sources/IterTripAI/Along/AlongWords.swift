import Foundation
import IterCosts
import IterPlan

/// Every word the corridor search shows, each with its spoken twin where they differ: the one words file of the corridor. Pure
/// functions of figures; the search's model and Results take their words from here and write none of their own. English literals: the
/// package has no string catalogue yet (as `CostsText`).
///
/// Formats (DESIGN 6.1, 2.3): every duration is driving time and is written by the cost core's one function for it,
/// `CostsText.drivingTotal` (hours and minutes at any size, never days, a number joined to its unit by a no-break space, as the Day
/// pane writes its Driving) and spoken by `CostsText.drivingTotalSpoken`; the words around it ("more", "later", "about") are this
/// file's, and the direction is a word, so only a figure of 0 or more is ever written. A routed detour's distance is the trip's,
/// tenths at every length ("3.9 mi"), and it never says "about"; the straight line from the route is a distance outside a trip, one
/// decimal under 10 and whole above ("2.1 mi", "12 mi"), and shows only on the place card; an estimate carries "about" and no
/// distance.
public enum AlongWords {
    // MARK: Chips and sorts

    /// The chip's word (DESIGN 2.1's road chips): "Fuel", "Rest Areas", "EV Chargers", "Photo Spots".
    public static func chip(_ kind: AlongKind) -> String {
        switch kind {
        case .fuel: "Fuel"
        case .food: "Food"
        case .lodging: "Lodging"
        case .sights: "Sights"
        case .viewpoints: "Viewpoints"
        case .parks: "Parks"
        case .restAreas: "Rest Areas"
        case .evChargers: "EV Chargers"
        case .photo: "Photo Spots"
        }
    }

    /// One place's kind, as a row's third line leads with it: "Fuel", "Sight", "Photo Spot".
    public static func kindName(_ kind: AlongKind) -> String {
        switch kind {
        case .fuel: "Fuel"
        case .food: "Food"
        case .lodging: "Lodging"
        case .sights: "Sight"
        case .viewpoints: "Viewpoint"
        case .parks: "Park"
        case .restAreas: "Rest Area"
        case .evChargers: "EV Charger"
        case .photo: "Photo Spot"
        }
    }

    /// The Sort menu's items along a route: "Least Detour", "Route Order", "Best Light" (Find's own word for its score sort).
    public static func order(_ order: AlongOrder) -> String {
        switch order {
        case .leastDetour: "Least Detour"
        case .routeOrder: "Route Order"
        case .bestLight: "Best Light"
        }
    }

    // MARK: The area chip and a row

    /// The area chip (DESIGN 2.5, "Along Day 3's route"): `dayIndex` is 0-based; nil is the whole trip, "Along the trip's route".
    public static func area(dayIndex: Int?) -> String { "Along \(route(dayIndex))" }

    /// A row's figure line, the detour alone: routed "9 min more · 3.9 mi more", the distance only when the road grows,
    /// never "about" (a routed figure is not a guess); estimated "about 7 min more", never a distance (DESIGN 6.1); "On the way" at 0 or less,
    /// never "0 min". DESIGN 2.3's routed example ("about 7 min more · 3.4 mi") is a known slip: a routed figure never says "about".
    public static func figureLine(_ detour: Detour, unit: DistanceUnit, locale: Locale) -> String {
        if detour.isOnTheWay { return onTheWay }
        let time = "\(CostsText.drivingTotal(minutes: detour.minutes, locale: locale)) more"
        guard detour.basis == .routed else { return "about \(time)" }
        guard let tenths = detour.tenths?.value(in: unit), tenths > 0 else { return time }
        return "\(time) · \(tenthsShown(tenths, unit: unit, locale: locale)) more"
    }

    /// The figure line spoken: "9 minutes more, 3.9 miles more", "about 7 minutes more", "On the way". Spoken figures are the cost
    /// core's, English in every region (`CostsText.drivingTotalSpoken`, `distanceSpoken`), so no locale is taken.
    public static func figureLineSpoken(_ detour: Detour, unit: DistanceUnit) -> String {
        if detour.isOnTheWay { return onTheWay }
        let time = "\(CostsText.drivingTotalSpoken(minutes: detour.minutes)) more"
        guard detour.basis == .routed else { return "about \(time)" }
        guard let tenths = detour.tenths?.value(in: unit), tenths > 0 else { return time }
        return "\(time), \(CostsText.distanceSpoken(tenths: tenths, unit: unit)) more"
    }

    public static let onTheWay = "On the way"

    /// A row's third line: "Fuel · between Libby and Sandpoint"; without a kind, "Between Libby and Sandpoint".
    public static func betweenLine(kind: AlongKind?, from: String, to: String) -> String {
        guard let kind else { return "Between \(from) and \(to)" }
        return "\(kindName(kind)) · between \(from) and \(to)"
    }

    /// The third line spoken: "Fuel, between Libby and Sandpoint".
    public static func betweenLineSpoken(kind: AlongKind?, from: String, to: String) -> String {
        guard let kind else { return "Between \(from) and \(to)" }
        return "\(kindName(kind)), between \(from) and \(to)"
    }

    // MARK: The place card's fact

    /// The label of the one place the straight-line distance may show: the place card's facts, never the figure line.
    public static let straightLineFromRoute = "Straight line from the route"

    /// That distance, outside a trip (DESIGN 6.1): "2.1 mi", "12 mi", "3.4 km": under 10 in the trip's tenths form, from 10 in the
    /// cost core's whole form (`CostsText.distance(whole:)`); "–" for a distance the core calls unknown.
    public static func straightLine(meters: Int, unit: DistanceUnit, locale: Locale) -> String {
        guard let figure = outsideTrip(meters: meters, unit: unit) else { return CostsText.unknown }
        return figure.isWhole ? CostsText.distance(whole: figure.value, unit: unit, locale: locale)
                              : tenthsShown(figure.value, unit: unit, locale: locale)
    }

    /// Spoken: "2.1 miles, straight line from the route", "12 miles, …": the cost core's spoken distance, tenths under 10 and whole
    /// from 10, as shown. A distance the cost core calls unknown (beyond a million kilometres) is said as every unknown figure is,
    /// "no data" (`CostsText.unknownSpoken`), as its shown form is "–".
    public static func straightLineSpoken(meters: Int, unit: DistanceUnit) -> String {
        let distance = outsideTrip(meters: meters, unit: unit).map {
            $0.isWhole ? CostsText.distanceSpoken(whole: $0.value, unit: unit) : CostsText.distanceSpoken(tenths: $0.value, unit: unit)
        }
        return "\(distance ?? CostsText.unknownSpoken), straight line from the route"
    }

    // MARK: The foot

    /// "Searched 8 areas along Day 2's route · Apple Maps": `sources` are the names of the sources actually asked, so no line implies
    /// a source that was not.
    public static func searched(areas: Int, dayIndex: Int?, sources: [String]) -> String {
        let base = "Searched \(count(areas, "area", "areas")) along \(route(dayIndex))"
        return sources.isEmpty ? base : "\(base) · \(sources.joined(separator: ", "))"
    }

    /// Spoken: "Searched 8 areas along Day 2's route, Apple Maps".
    public static func searchedSpoken(areas: Int, dayIndex: Int?, sources: [String]) -> String {
        let base = "Searched \(count(areas, "area", "areas")) along \(route(dayIndex))"
        return sources.isEmpty ? base : "\(base), \(sources.joined(separator: ", "))"
    }

    /// The count of the open sources, when the host let them be asked: "Searched 4 areas with 5 sources".
    public static func searchedOpenSources(areas: Int, sources: Int) -> String {
        "Searched \(count(areas, "area", "areas")) with \(count(sources, "source", "sources"))"
    }

    /// A partial search: "Searched about the first 179 mi of Day 2's route". The figure is a proportion
    /// of the cut drive, never measured to the tenth, so it is whole and says "about". nil without a figure.
    public static func searchedFirst(_ covered: WholeUnits, unit: DistanceUnit, dayIndex: Int?, locale: Locale) -> String? {
        guard let whole = covered.value(in: unit) else { return nil }
        return "Searched about the first \(CostsText.distance(whole: whole, unit: unit, locale: locale)) of \(route(dayIndex))"
    }

    /// Spoken: "Searched about the first 179 miles of Day 2's route", "… the first 1,412 miles …" (`CostsText.distanceSpoken`).
    public static func searchedFirstSpoken(_ covered: WholeUnits, unit: DistanceUnit, dayIndex: Int?) -> String? {
        guard let whole = covered.value(in: unit) else { return nil }
        return "Searched about the first \(CostsText.distanceSpoken(whole: whole, unit: unit)) of \(route(dayIndex))"
    }

    /// A shown row whose routed detour landed over his limit (marked, never moved): "Over your 10 min limit".
    public static func overDetourLimit(_ minutes: Int, locale: Locale) -> String {
        "Over your \(CostsText.drivingTotal(minutes: max(0, minutes), locale: locale)) limit"
    }
    /// Spoken: "Over your 10 minute limit".
    public static func overDetourLimitSpoken(_ minutes: Int) -> String {
        let m = max(0, minutes)
        if m >= 60 { return "Over your \(CostsText.drivingTotalSpoken(minutes: m)) limit" }
        return "Over your \(m) minute limit"
    }

    /// "Showing 8 of 23".
    public static func showing(_ shown: Int, of total: Int) -> String { "Showing \(shown) of \(total)" }

    /// "1 already in this trip", "3 already in this trip".
    public static func alreadyInTrip(_ count: Int) -> String { "\(count) already in this trip" }

    /// When every drive searched is a straight-line estimate: "Day 2's drive is a straight-line estimate, so places
    /// along the real road may be missed and every detour is rough." When only some are: "Part of Day 2's drive is a straight-line
    /// estimate, so places along the real road may be missed there and detours on it are rough." The trip's form says "The trip's
    /// drive".
    public static func estimateFoot(dayIndex: Int?, allEstimated: Bool) -> String {
        let whose = dayIndex.map { "Day \($0 + 1)'s drive" } ?? "the trip's drive"
        if allEstimated {
            return "\(capitalised(whose)) is a straight-line estimate, so places along the real road may be missed and every detour is rough."
        }
        return "Part of \(whose) is a straight-line estimate, so places along the real road may be missed there and detours on it are rough."
    }

    // MARK: The Add confirmation

    /// The confirmation's lines that carry a time or a duration, in order: every stop the add makes unreachable first, the
    /// detour, the day's start and end when they move (no end for a day with a stop that no longer fits), each day's driving when it
    /// changes, and the next day's start when it moves. Two judgments: the detour line is exact ("9 min more · 3.9 mi more") when
    /// its three drives are routed (`.routed`) and reads "about 7 min more" otherwise, as the row does; every other figure says
    /// "about" exactly when a drive it is computed from is a straight-line estimate (`InsertionFigures`), so "9 min
    /// more · 3.9 mi more" may stand beside "Sunday ends about 54 min later". Every figure is a difference of the two schedules as
    /// shown: the detour is the change the driving lines print. `dayName` names a day by its index ("Sunday"), the caller's own formatter. Words with no figure are in
    /// `confirmationNotes`. Shown: "Sunday ends about 52 min later", "East Glacier: Does not fit · short about 23 min".
    public static func confirmationLines(_ effect: InsertionEffect, dayName: (Int) -> String, unit: DistanceUnit, locale: Locale)
        -> [String] {
        confirmation(effect, dayName: dayName, unit: unit, locale: locale, spoken: false).lines
    }

    /// Spoken: "Sunday ends about 52 minutes later", "East Glacier: does not fit, about 23 minutes short".
    public static func confirmationLinesSpoken(_ effect: InsertionEffect, dayName: (Int) -> String, unit: DistanceUnit) -> [String] {
        confirmation(effect, dayName: dayName, unit: unit, locale: Locale(identifier: "en_US_POSIX"), spoken: true).lines
    }

    /// The confirmation's lines with no figure: "Drives estimated", first, whenever any figure shown says "about" (the day note's
    /// own words, DESIGN 2.5); "On the way" for a detour of 0 or less, routed or forecast, the row's own words (never "0 min" and
    /// never "about 0 min more"); "Sunday ends at the same time" ("at about the same time" when that end rests on a straight-line
    /// drive); a conflict that has no figure ("East Glacier: Out of order"); and, when the stop's role does not refill this trip's
    /// vehicle, `CostsText.notARefill`, that sentence's one home, shared with the stop's road section and shown and spoken alike.
    public static func confirmationNotes(_ effect: InsertionEffect, dayName: (Int) -> String) -> [String] {
        confirmation(effect, dayName: dayName, unit: .miles, locale: Locale(identifier: "en_US_POSIX"), spoken: false).notes
    }

    /// Spoken twins of the notes.
    public static func confirmationNotesSpoken(_ effect: InsertionEffect, dayName: (Int) -> String) -> [String] {
        confirmation(effect, dayName: dayName, unit: .miles, locale: Locale(identifier: "en_US_POSIX"), spoken: true).notes
    }

    static func confirmation(_ effect: InsertionEffect, dayName: (Int) -> String, unit: DistanceUnit, locale: Locale, spoken: Bool)
        -> (lines: [String], notes: [String]) {
        let figures = effect.outcome.figures
        var lines: [String] = [], notes: [String] = []
        // Two judgments: the detour by its three drives (`Detour.basis`), every other figure by the drives it is computed from
        // (`InsertionFigures`' estimates). "Drives estimated" leads the notes when any figure shown says "about".
        var saidAbout = false
        func about(_ estimated: Bool) -> String {
            guard estimated else { return "" }
            saidAbout = true
            return "about "
        }
        func time(_ minutes: Int) -> String {
            spoken ? CostsText.drivingTotalSpoken(minutes: minutes) : CostsText.drivingTotal(minutes: minutes, locale: locale)
        }

        // A stop the add makes unreachable leads.
        for conflict in figures.conflictsAdded {
            switch conflict.issue {
            case .driveDoesNotFit(let short):
                let minutes = time(shortMinutes(short)), roughly = about(conflict.isEstimated)
                lines.append(spoken ? "\(conflict.stopName): does not fit, \(roughly)\(minutes) short"
                                    : "\(conflict.stopName): Does not fit · short \(roughly)\(minutes)")
            case .outOfOrder: notes.append("\(conflict.stopName): \(spoken ? "out of order" : "Out of order")")
            case .windowMissing: notes.append("\(conflict.stopName): \(spoken ? "no light window" : "No light window")")
            case .driveEstimated: notes.append("\(conflict.stopName): \(spoken ? "drive estimated" : "Drive estimated")")
            }
        }

        // The detour, as the effect derived it: the change in the shown driving, routed or forecast. At 0 or less it says "On the
        // way" (DESIGN 6.1), the same words as the row, routed or forecast.
        let drivingLines = [figures.eveningBeforeDriving, figures.driving].compactMap { $0 }.filter { $0.minutesAfter != $0.minutesBefore }
        if figures.detour.isOnTheWay {
            notes.append(onTheWay)
        } else {
            lines.append(spoken ? figureLineSpoken(figures.detour, unit: unit)
                                : figureLine(figures.detour, unit: unit, locale: locale))
            if figures.detour.basis == .estimated { saidAbout = true }
        }

        // A day's start or end, worded only when it moves. A day the add leaves with a stop that no longer fits says nothing about its
        // end: the conflict above is the true statement, and its end time is the bound stop's, not his arrival.
        let conflictDays = Set(figures.conflictsAdded.map(\.dayIndex))
        func move(_ index: Int, _ before: Date?, _ after: Date?, _ verb: String, estimated: Bool) {
            guard let before, let after else { return }
            let name = dayName(index)
            let minutes = Scheduler.shownMinute(after) - Scheduler.shownMinute(before)
            if minutes == 0 {
                if verb == "ends" { notes.append("\(name) ends at \(about(estimated))the same time") }
                return
            }
            lines.append("\(name) \(verb) \(about(estimated))\(time(abs(minutes))) \(minutes > 0 ? "later" : "earlier")")
        }
        move(effect.dayIndex, figures.dayStartBefore, figures.dayStartAfter, "starts", estimated: figures.dayStartEstimated)
        if !conflictDays.contains(effect.dayIndex) {
            move(effect.dayIndex, figures.dayEndBefore, figures.dayEndAfter, "ends", estimated: figures.dayEndEstimated)
        }

        for driving in drivingLines {
            let now = about(figures.estimatedDays.contains(driving.dayIndex))
            let was = about(figures.estimatedDaysBefore.contains(driving.dayIndex))
            let day = dayName(driving.dayIndex)
            lines.append("\(day)'s driving: \(now)\(time(driving.minutesAfter)), was \(was)\(time(driving.minutesBefore))")
        }

        // The next day, only when its start moves.
        if let next = figures.nextDayIndex, let before = figures.nextDayStartBefore, let after = figures.nextDayStartAfter,
           Scheduler.shownMinute(after) != Scheduler.shownMinute(before) {
            move(next, before, after, "starts", estimated: figures.nextDayStartEstimated)
        }
        if effect.isRefillMismatch { notes.append(CostsText.notARefill) }
        if saidAbout { notes.insert(CostsText.drivesEstimated, at: 0) }
        return (lines, notes)
    }

    /// A shortfall in whole minutes, rounded up: 1,368 s is 23 min.
    static func shortMinutes(_ seconds: TimeInterval) -> Int { Int((max(0, seconds) / 60).rounded(.up)) }

    /// The foot's last line (Results may drop it when the foot will not fit a 375 pt phone in two lines).
    public static let noRatings = "No ratings, hours or prices here; Apple's place card has them"

    // MARK: Pieces

    /// "Day 2's route" or "the trip's route".
    static func route(_ dayIndex: Int?) -> String { dayIndex.map { "Day \($0 + 1)'s route" } ?? "the trip's route" }

    /// "3.9 mi", "412.0 mi", "6.4 km": the trip's own distance format (`CostsText.distance`).
    static func tenthsShown(_ tenths: Int, unit: DistanceUnit, locale: Locale) -> String {
        CostsText.distance(miles: unit == .miles ? tenths : nil, kilometers: unit == .kilometers ? tenths : nil, unit: unit, locale: locale)
    }

    /// A distance outside a trip: tenths under 10, whole units from 10, each rounded once from the whole metres (IterCosts' rule for
    /// the tenths); nil for a distance IterCosts calls unknown.
    static func outsideTrip(meters: Int, unit: DistanceUnit) -> (value: Int, isWhole: Bool)? {
        guard let tenths = ShownDrive.tenths(meters: Double(max(0, meters))).value(in: unit) else { return nil }
        if tenths < 100 { return (tenths, false) }
        let whole = unit == .miles ? DetourMath.roundDiv(max(0, meters) * 1_000, 1_609_344) : DetourMath.roundDiv(max(0, meters), 1_000)
        return (whole, true)
    }

    static func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }

    static func capitalised(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }
}
