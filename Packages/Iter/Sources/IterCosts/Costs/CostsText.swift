import Foundation
import IterModel

/// The unit a trip's distances are shown in: a metric region shows kilometers (DESIGN 6.1); fuel keeps US units either way.
public enum DistanceUnit: Hashable, Sendable {
    case miles, kilometers

    /// The unit of the locale's measurement system; the caller applies Settings' override.
    public init(locale: Locale) {
        self = locale.measurementSystem == .metric ? .kilometers : .miles
    }
}

/// The figures and words of the cost screens as strings, in the words of DESIGN 6.1, 6.6 and 2.5 (which outrank PLAN 2.8.1 and 2.13). Pure
/// functions of the display-unit integers, Foundation only: IterCosts cannot use IterUI's formatters, so numbers go through `Decimal`'s
/// format style, which is exact for tenths, hundredths and thousandths and follows `locale` for the separators. The words are English
/// literals: this target has no string catalogue yet.
public enum CostsText {
    /// A figure that is unknown: never a partial sum and never 0 (U+2013).
    public static let unknown = "–"

    /// What VoiceOver says for a figure shown as `unknown`: the kit's word for a missing value (IterUI's `CloudBars`, "no data"), so the
    /// trip speaks as the rest of the app does. Its one home, for every module that speaks a figure.
    public static let unknownSpoken = "no data"

    /// A Fuel or Charge stop that does not refill the trip's vehicle (`RefillKind.of`). Read by a stop's road section and by the
    /// find-stops confirmation, shown and spoken as it is.
    public static let notARefill = "Does not count as a refill for this trip's vehicle"

    /// The note that a figure rests on a straight-line drive: under a Day pane's flags (alone, or before "fuel range not checked") and
    /// first among an Add confirmation's notes when any of its figures says "about". Shown and spoken as it is.
    public static let drivesEstimated = "Drives estimated"

    /// "175.0 mi" or "281.6 km": always the tenth inside a trip. Made from the leaves of `LegCosts`, `DayCosts` or `TripTotals`, never
    /// from meters, which would round a second time.
    public static func distance(miles: Int?, kilometers: Int?, unit: DistanceUnit, locale: Locale = .current) -> String {
        distance(tenths: unit == .miles ? miles : kilometers, unit: unit, locale: locale)
    }

    /// A whole distance, "290 mi", "1,050 km", "0 mi": the unit as the tenths form writes it, the figure with the locale's grouping (only
    /// between groups of three digits). For a figure that is whole by its nature, the fuel range check's range ("range about 290 mi")
    /// and a stretch given as a lower bound ("at least 312 mi"); inside a trip a distance keeps its tenth.
    public static func distance(whole: Int, unit: DistanceUnit, locale: Locale = .current) -> String {
        "\(whole.formatted(.number.locale(locale))) \(unit == .miles ? "mi" : "km")"
    }

    /// A distance inside a trip in words, as VoiceOver reads the figure the screen shows: "175.0 miles", "1,050.3 miles", "0.4 miles",
    /// "281.6 kilometers". The tenth is always said, as the screen always shows it, and the unit is always plural. Spoken figures are
    /// English, as every spoken word of ours is (`drivingTotalSpoken` too): the figure is grouped the English way in every region, so
    /// an English sentence never carries a "1.050,3".
    public static func distanceSpoken(tenths: Int, unit: DistanceUnit) -> String {
        let sign = tenths < 0 ? "-" : "", magnitude = tenths.magnitude
        return "\(sign)\(spokenGroups(magnitude / 10)).\(magnitude % 10) \(unit == .miles ? "miles" : "kilometers")"
    }

    /// `distance(whole:)` in words: "290 miles", "1 mile", "1,050 miles", "0 miles", "1 kilometer". English, as
    /// `distanceSpoken(tenths:unit:)`.
    public static func distanceSpoken(whole: Int, unit: DistanceUnit) -> String {
        let word = unit == .miles ? (whole == 1 ? "mile" : "miles") : (whole == 1 ? "kilometer" : "kilometers")
        return "\(whole < 0 ? "-" : "")\(spokenGroups(whole.magnitude)) \(word)"
    }

    /// "5.5 gal" or "43.8 kWh"; unknown without a vehicle (no unit).
    public static func energy(tenths: Int?, unit: EnergyUnit?, locale: Locale = .current) -> String {
        guard let tenths, let unit else { return unknown }
        return "\(scaled(tenths, places: 1, locale)) \(unit == .gallons ? "gal" : "kWh")"
    }

    /// "$17.04", dollars and cents.
    public static func money(cents: Int?, locale: Locale = .current) -> String {
        cents.map { dollars($0, places: 2, locale) } ?? unknown
    }

    /// "$3.098": a price to the thousandth; with `unit`, as it reads standing alone (DESIGN 6.1): "$3.098 per gallon", "$0.160 per kWh".
    public static func price(milli: Int?, per unit: EnergyUnit? = nil, locale: Locale = .current) -> String {
        guard let milli else { return unknown }
        let figure = dollars(milli, places: 3, locale)
        return unit.map { "\(figure) per \($0 == .gallons ? "gallon" : "kWh")" } ?? figure
    }

    /// Miles per gallon exactly as the arithmetic uses it: up to two decimals, trailing zeros dropped ("32", "31.5", "4.32"), so the screen
    /// never shows a figure the arithmetic did not use. DESIGN's one decimal is met at the input (the custom field takes one). A figure the
    /// arithmetic would call unknown (not above 0, or above 10,000) is "–" here too. kWh per 100 mi is `economy`'s.
    public static func mpg(_ value: Double?, locale: Locale = .current) -> String {
        economyFigure(value, places: 0...2, locale)
    }

    /// The trip's Custom economy figure, always to one decimal ("30.0", "27.5"; DESIGN 6.1), so his own figure never reads as an
    /// EPA rating. The field takes tenths (`EconomyInput`), so this is the figure the arithmetic uses. "–" as `mpg`.
    public static func customMPG(_ value: Double?, locale: Locale = .current) -> String {
        economyFigure(value, places: 1...1, locale)
    }

    /// "32 mpg", or "25.5 kWh/100 mi" and "25.0 kWh/100 mi": kWh per 100 mi always to one decimal (DESIGN 6.1, Fuel), which is all the
    /// EPA catalogue and the vehicle form give it, so it too is the figure the arithmetic uses. "–" without a figure or a vehicle.
    public static func economy(_ value: Double?, unit: EnergyUnit?, locale: Locale = .current) -> String {
        guard let unit, value != nil else { return unknown }
        guard unit == .kilowattHours else { return "\(mpg(value, locale: locale)) mpg" }
        return "\(economyFigure(value, places: 1...1, locale)) kWh/100 mi"
    }

    /// Where a leg's price comes from, in the words of DESIGN 6.6: "Libby, entered Jun 11", "Your price, entered Jun 11", "EIA Rocky Mountain
    /// average, week of Jun 7" (", latest available" after a failed fetch); nil when it has none (the figure reads "–" beside Add Price).
    /// A date is month and day, and the year when it is not `now`'s (6.1). A time he typed is read in `timeZone`; a week is EIA's Monday and
    /// always read in UTC.
    public static func sourceText(_ source: LegPrice.Source, now: Date, timeZone: TimeZone = .current, locale: Locale = .current) -> String? {
        let lines = sourceParts(source, now: now, timeZone: timeZone, locale: locale)
        return lines.isEmpty ? nil : lines.joined(separator: " ")
    }

    /// `sourceText` in its two lines, as a narrow column draws it (DESIGN 4.4: "wrapped after its comma", the comma kept on the first):
    /// ["Libby,", "entered Jun 11"], ["Moab, Utah,", "entered Jun 11"], ["EIA Rocky Mountain average,", "week of Jun 7, latest
    /// available"]; one line, ["Finding the regional price…"], while it is found; [] when there is none. Joined with a space they are
    /// `sourceText`, so a view stacks them and never splits a sentence it was given: a name may hold a comma of its own.
    public static func sourceParts(_ source: LegPrice.Source, now: Date, timeZone: TimeZone = .current, locale: Locale = .current) -> [String] {
        if case .pending = source { return ["Finding the regional price…"] }
        return parts(of: source, now: now, timeZone: timeZone, locale: locale).map { ["\($0.name),", $0.date] } ?? []
    }

    /// The Gas price line of a level, from that level's legs (DESIGN 6.6, R7-2): "Gas price  EIA Rocky Mountain average, week of Jun 7" for one
    /// source among its priced legs, "Gas prices  2 sources" for several, "Gas price  Finding the regional price…" when no leg has a price yet
    /// and one is still loading with nothing cached; nil otherwise. The grade note ("$3.199 was for Regular", `skippedText`) is the caller's,
    /// from `LegPrice.skippedForGrade`, wherever it names a source.
    public static func gasPrice(_ legs: [LegPrice], now: Date, timeZone: TimeZone = .current, locale: Locale = .current) -> (label: String, value: String)? {
        let groups = FuelPriceResolver.groups(of: legs)
        if groups.count > 1 { return (label: "Gas prices", value: "\(groups.count) sources") }
        if let only = groups.first {
            return sourceText(only.source, now: now, timeZone: timeZone, locale: locale).map { (label: "Gas price", value: $0) }
        }
        return legs.contains { $0.source == .pending } ? (label: "Gas price", value: "Finding the regional price…") : nil
    }

    /// One source of Summary's Vehicle and Price block on its two lines (DESIGN 2.12): "Libby · $3.199" over "entered Jun 11 · legs 4–5"; "Your
    /// price · $3.098" over "entered Jun 11 · legs 1–3"; "EIA Rocky Mountain average · $3.098" over "week of Jun 7 · legs 1–5". The grade note
    /// is the caller's, as for `gasPrice`.
    public static func sourceRow(_ group: SourceLegs, now: Date, timeZone: TimeZone = .current, locale: Locale = .current) -> (title: String, detail: String)? {
        parts(of: group.source, now: now, timeZone: timeZone, locale: locale).map {
            (title: "\($0.name) · \(price(milli: group.priceMilli, locale: locale))", detail: "\($0.date) · \(legRanges(group.legs))")
        }
    }

    /// The credit EIA's figure carries (DESIGN 6.6, Summary's foot): "Source: U.S. Energy Information Administration, published Tue, Jun 8";
    /// the source alone when the publication date is not known. The date is read in UTC, as the week is.
    public static func eiaCredit(_ average: RegionalAverage, now: Date, locale: Locale = .current) -> String {
        let source = "Source: U.S. Energy Information Administration"
        return average.published.map { "\(source), published \(day($0, now: now, in: .gmt, locale, weekday: true))" } ?? source
    }

    /// The legs a source prices, by number: "legs 4–5", "leg 3", "legs 1–2, 4" (DESIGN 2.12, 2.5). At least one range.
    public static func legRanges(_ ranges: [ClosedRange<Int>]) -> String {
        let list = ranges.map { $0.count == 1 ? "\($0.lowerBound)" : "\($0.lowerBound)–\($0.upperBound)" }.joined(separator: ", ")
        return "\(ranges.map(\.count).reduce(0, +) == 1 ? "leg" : "legs") \(list)"
    }

    /// A drive row's fuel line, always in one form (DESIGN 4.4, 2.5): "2.8 gal · $8.67 at $3.098"; with no price "2.8 gal · no price"; nil
    /// where the row has no fuel line (no vehicle, or the drive still loading). The source is named above this row, not in it.
    public static func driveFuel(_ leg: LegCosts, unit: EnergyUnit?, locale: Locale = .current) -> String? {
        guard let tenths = leg.energyTenths, let unit else { return nil }
        let amount = energy(tenths: tenths, unit: unit, locale: locale)
        guard let cents = leg.fuelCents, let milli = leg.priceMilli else { return "\(amount) · no price" }
        return "\(amount) · \(money(cents: cents, locale: locale)) at \(price(milli: milli, locale: locale))"
    }

    /// What a skipped price was typed for: "Your $3.098 was for Regular" (the trip's), "$3.199 was for Regular" (a fuel stop's).
    public static func skippedText(_ skipped: SkippedPrice, locale: Locale = .current) -> String {
        let amount = price(milli: skipped.milli, locale: locale), grade = skipped.grade.rawValue.capitalized
        switch skipped.origin {
        case .trip: return "Your \(amount) was for \(grade)"
        case .fuelStop: return "\(amount) was for \(grade)"
        }
    }

    /// "2 of 3 nights in this trip": a stay that runs past the trip, on its Summary row, in secondary text (DESIGN 2.5, 2.12). `of` is the
    /// stay's nights as typed; `counted` is what `TripCostInputs` put inside the trip.
    public static func nightsInTrip(_ counted: Int, of nights: Int) -> String {
        "\(counted) of \(nights) nights in this trip"
    }

    /// "2 nights · 2 unpriced": the nights with a stay, and how many of them have no price yet.
    public static func lodgingCaption(nights: Int, unpriced: Int) -> String {
        let count = Self.nights(nights)
        return unpriced > 0 ? "\(count) · \(unpriced) unpriced" : count
    }

    /// "4 of 5 legs priced": a day or trip whose fuel is unknown because some of its legs have no price.
    public static func legsPriced(_ priced: Int, of total: Int) -> String {
        "\(priced) of \(total) \(total == 1 ? "leg" : "legs") priced"
    }

    /// "105.3 mi from Libby · 194.9 mi today · 428.3 mi from Great Falls"; a part with no name to point at (no previous stop, no start
    /// place) is left out.
    public static func threeDistances(_ distances: ThreeDistances, locale: Locale = .current) -> String {
        func shown(_ tenths: Int?) -> String { distance(tenths: tenths, unit: distances.unit, locale: locale) }
        return [distances.previousName.map { "\(shown(distances.fromPrevious)) from \($0)" },
                "\(shown(distances.today)) today",
                distances.startName.map { "\(shown(distances.fromStart)) from \($0)" }].compactMap { $0 }.joined(separator: " · ")
    }

    /// "entered Jun 11": when he typed a price (DESIGN 6.1, Date as a stamp), read in `timeZone`, with the year when it is not `now`'s.
    public static func entered(_ setAt: Date, now: Date, timeZone: TimeZone = .current, locale: Locale = .current) -> String {
        "entered \(day(setAt, now: now, in: timeZone, locale))"
    }

    /// "Regular", "Midgrade", "Premium", "Diesel": a grade as the Fuel grade row and `skippedText` print it (DESIGN 2.13).
    public static func gradeName(_ grade: Vehicle.FuelGrade) -> String {
        grade.rawValue.capitalized
    }

    /// "per gallon" or "per kWh", after a price field (DESIGN 6.1, Price).
    public static func perUnit(_ unit: EnergyUnit) -> String {
        unit == .gallons ? "per gallon" : "per kWh"
    }

    /// The thousandths a price field takes (DESIGN 4.6): $0.500 to $20.000 a gallon, $0.010 to $2.000 a kWh.
    public static func priceRange(_ unit: EnergyUnit) -> ClosedRange<Int> {
        unit == .gallons ? 500...20_000 : 10...2_000
    }

    /// "Enter a price from $0.500 to $20.000": what a price field says under a value it did not take (DESIGN 4.6).
    public static func priceRangeMessage(_ unit: EnergyUnit, locale: Locale = .current) -> String {
        let range = priceRange(unit)
        return "Enter a price from \(price(milli: range.lowerBound, locale: locale)) to \(price(milli: range.upperBound, locale: locale))"
    }

    /// "Use $3.098 (last used)": the price he typed last, offered where no average serves (DESIGN 2.13, 4.6); nil with none.
    public static func lastUsed(milli: Int?, locale: Locale = .current) -> String? {
        milli.map { "Use \(price(milli: $0, locale: locale)) (last used)" }
    }

    /// A stay's price beside its total (DESIGN 2.4, 2b): "$189.00 per night" when the total divides evenly by the nights, else the
    /// total with its nights, "$500.00 for 3 nights". Every money figure is exact in cents: no per-night figure is rounded.
    public static func stayPrice(totalCents: Int, nights: Int, locale: Locale = .current) -> String {
        guard nights >= 1 else { return unknown }
        guard totalCents % nights == 0 else { return "\(money(cents: totalCents, locale: locale)) for \(Self.nights(nights))" }
        return "\(money(cents: totalCents / nights, locale: locale)) per night"
    }

    /// The Stay module's budget warning, exact in cents for the whole stay (DESIGN 2.4, 2b): "Over your $200.00 a night budget by
    /// $12.00" for one night, "Over your $200.00 a night budget by $36.00 for 3 nights" for more, the total less the budget times the
    /// nights; nil when not over, and with no budget (0 or less, which Trip Settings stores as none).
    public static func overBudget(totalCents: Int, nights: Int, budgetCents: Int, locale: Locale = .current) -> String? {
        let (allowed, overflow) = budgetCents.multipliedReportingOverflow(by: nights)
        guard nights >= 1, budgetCents > 0, !overflow, totalCents > allowed else { return nil }
        let over = money(cents: totalCents - allowed, locale: locale)
        let sentence = "Over your \(money(cents: budgetCents, locale: locale)) a night budget by \(over)"
        return nights == 1 ? sentence : "\(sentence) for \(Self.nights(nights))"
    }

    /// "Fri, Nov 20" or "Fri, Nov 20, 2026": a date as DESIGN 6.1 writes one, read in `timeZone`, with the year when it is not `now`'s.
    /// The Garage foot's EPA file date (2.14, a calendar date: read it in UTC) and the Stay module's dates.
    public static func date(_ date: Date, now: Date, timeZone: TimeZone = .current, locale: Locale = .current) -> String {
        day(date, now: now, in: timeZone, locale, weekday: true)
    }

    /// The nights a stay covers (DESIGN 2.4, 2b): "Sat, Jun 12 → Sun, Jun 13 · 1 night", the first night's date to the morning after the
    /// last, each with its year when that is not `now`'s (6.1, Date).
    public static func stayDates(firstNight: LocalDay, nights: Int, now: Date, timeZone: TimeZone = .current,
                                 locale: Locale = .current) -> String {
        let first = date(firstNight.noon(in: timeZone), now: now, timeZone: timeZone, locale: locale)
        let morningAfter = date(firstNight.adding(days: nights).noon(in: timeZone), now: now, timeZone: timeZone, locale: locale)
        return "\(first) → \(morningAfter) · \(Self.nights(nights))"
    }

    /// The header's Days pair (DESIGN 2.5): "2 · 1 night", "4 · 3 nights" (`TripCostInputs.calendarNights`).
    public static func daysValue(days: Int, nights: Int) -> String {
        "\(days) · \(Self.nights(nights))"
    }

    /// A sum of driving time, a day's or a trip's (DESIGN 6.1 Driving total): hours and minutes at any size, never days, since a
    /// driving total is not elapsed time. "38 min", "2 h", "10 h 17 min", "52 h 10 min"; "–" for nil (a drive still loading). Below 48 h
    /// it reads as the house's short duration does (IterUI's `TimeText.shortDuration`): a number and its unit are joined by a no-break
    /// space, so a line never ends on the number (DESIGN 4.4). A countdown keeps 6.1's own form and does not come here. "h" and "min"
    /// are written here in English, as every word of the cost core is; the house localizes its own through IterUI's catalogue, and the
    /// two agree in English only.
    public static func drivingTotal(minutes: Int?, locale: Locale = .current) -> String {
        guard let minutes else { return unknown }
        let total = max(0, minutes), hours = total / 60, rest = total % 60
        let h = "\(hours.formatted(.number.locale(locale)))\u{00A0}h", m = "\(rest.formatted(.number.locale(locale)))\u{00A0}min"
        return hours == 0 ? m : rest == 0 ? h : "\(h) \(m)"
    }

    /// `drivingTotal` in words (DESIGN 9): "52 hours 10 minutes", "1 hour", "7 minutes", "0 minutes".
    public static func drivingTotalSpoken(minutes: Int) -> String {
        let total = max(0, minutes), hours = total / 60, rest = total % 60
        return [hours > 0 ? "\(hours) \(hours == 1 ? "hour" : "hours")" : nil,
                rest > 0 || hours == 0 ? "\(rest) \(rest == 1 ? "minute" : "minutes")" : nil].compactMap { $0 }.joined(separator: " ")
    }

    /// "1 night", "3 nights": every count of nights the cost screens print (DESIGN 2.4, 2.5, 2.12, 7.1).
    public static func nights(_ count: Int) -> String {
        "\(count) \(count == 1 ? "night" : "nights")"
    }

    private static func distance(tenths: Int?, unit: DistanceUnit, locale: Locale) -> String {
        tenths.map { "\(scaled($0, places: 1, locale)) \(unit == .miles ? "mi" : "km")" } ?? unknown
    }

    /// Digits in groups of three with a comma between, the English way: 1050 is "1,050". Integers only, no formatter and no region.
    private static func spokenGroups(_ value: UInt) -> String {
        let digits = Array(String(value))
        var out = ""
        for (index, digit) in digits.enumerated() {
            if index > 0, (digits.count - index) % 3 == 0 { out.append(",") }
            out.append(digit)
        }
        return out
    }

    /// An economy figure from its hundredths, with `places` decimals; "–" for one the arithmetic would call unknown.
    private static func economyFigure(_ value: Double?, places: ClosedRange<Int>, _ locale: Locale) -> String {
        guard let value, value > 0, value <= 10_000, (value * 100).rounded() > 0 else { return unknown }
        return (Decimal((value * 100).rounded()) / 100).formatted(.number.precision(.fractionLength(places)).locale(locale))
    }

    /// `value` / 10^places as an exact decimal. Decimal division by a power of ten has no binary rounding; a Double would.
    private static func scaled(_ value: Int, places: Int, _ locale: Locale) -> String {
        (Decimal(value) / pow(10, places)).formatted(.number.precision(.fractionLength(places)).locale(locale))
    }

    private static func dollars(_ value: Int, places: Int, _ locale: Locale) -> String {
        (Decimal(value) / pow(10, places)).formatted(.currency(code: "USD").precision(.fractionLength(places)).locale(locale))
    }

    /// A source split into its name and its dated words: "Libby" and "entered Jun 11", "EIA Rocky Mountain average" and "week of Jun 7[, latest
    /// available]". nil for no price or one still loading.
    private static func parts(of source: LegPrice.Source, now: Date, timeZone: TimeZone, locale: Locale) -> (name: String, date: String)? {
        switch source {
        case .fuelStop(_, let name, let setAt): (name: name, date: "entered \(day(setAt, now: now, in: timeZone, locale))")
        case .trip(let setAt): (name: "Your price", date: "entered \(day(setAt, now: now, in: timeZone, locale))")
        case .regional(let average, let isStale):
            (name: "EIA \(average.area.name) average", date: "week of \(day(average.week, now: now, in: .gmt, locale))" + (isStale ? ", latest available" : ""))
        case .pending, .none: nil
        }
    }

    /// "Jun 7", "Tue, Jun 8" with `weekday`; "Dec 14, 2026" when the year is not `now`'s in `zone`.
    private static func day(_ date: Date, now: Date, in zone: TimeZone, _ locale: Locale, weekday: Bool = false) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let base = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, calendar: calendar, timeZone: zone)
        let style = (weekday ? base.weekday(.abbreviated) : base).month(.abbreviated).day()
        return date.formatted(calendar.component(.year, from: date) == calendar.component(.year, from: now) ? style : style.year())
    }
}
