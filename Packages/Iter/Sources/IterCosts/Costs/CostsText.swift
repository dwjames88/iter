import Foundation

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

    /// "175.0 mi" or "281.6 km": always the tenth inside a trip (RP21). Made from the leaves of `LegCosts`, `DayCosts` or `TripTotals`, never
    /// from meters, which would round a second time.
    public static func distance(miles: Int?, kilometers: Int?, unit: DistanceUnit, locale: Locale = .current) -> String {
        distance(tenths: unit == .miles ? miles : kilometers, unit: unit, locale: locale)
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

    /// Miles per gallon, or kWh per 100 miles, exactly as the arithmetic uses it: up to two decimals, trailing zeros dropped ("32", "31.5",
    /// "4.32"), so the screen never shows a figure the arithmetic did not use. DESIGN's one decimal is met at the input (the custom field
    /// takes one). A figure the arithmetic would call unknown (not above 0, or above 10,000) is "–" here too.
    public static func mpg(_ value: Double?, locale: Locale = .current) -> String {
        guard let value, value > 0, value <= 10_000, (value * 100).rounded() > 0 else { return unknown }
        return (Decimal((value * 100).rounded()) / 100).formatted(.number.precision(.fractionLength(0...2)).locale(locale))
    }

    /// "32 mpg" or "25.5 kWh/100 mi" (DESIGN 6.1, Fuel); "–" without a figure or a vehicle.
    public static func economy(_ value: Double?, unit: EnergyUnit?, locale: Locale = .current) -> String {
        guard let unit, value != nil else { return unknown }
        return "\(mpg(value, locale: locale)) \(unit == .gallons ? "mpg" : "kWh/100 mi")"
    }

    /// Where a leg's price comes from, in the words of DESIGN 6.6: "Libby, entered Jun 11", "Your price, entered Jun 11", "EIA Rocky Mountain
    /// average, week of Jun 7" (", latest available" after a failed fetch); nil when it has none (the figure reads "–" beside Add Price).
    /// A date is month and day, and the year when it is not `now`'s (6.1). A time he typed is read in `timeZone`; a week is EIA's Monday and
    /// always read in UTC.
    public static func sourceText(_ source: LegPrice.Source, now: Date, timeZone: TimeZone = .current, locale: Locale = .current) -> String? {
        if case .pending = source { return "Finding the regional price…" }
        return parts(of: source, now: now, timeZone: timeZone, locale: locale).map { "\($0.name), \($0.date)" }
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
        let count = "\(nights) \(nights == 1 ? "night" : "nights")"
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

    private static func distance(tenths: Int?, unit: DistanceUnit, locale: Locale) -> String {
        tenths.map { "\(scaled($0, places: 1, locale)) \(unit == .miles ? "mi" : "km")" } ?? unknown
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
