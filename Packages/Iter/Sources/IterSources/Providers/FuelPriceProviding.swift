import Foundation

// Weekly regional retail fuel prices (EIA). Unlike the fetchers in ProviderProtocols.swift, a fuel price provider keeps its
// own figures: its fetch rule (on demand, a week fresh for 7 days, a wait after a failure) needs the cached week.

/// An area with a weekly retail price series. The raw strings are the contract with `IterCosts.EIAArea`, which names the same
/// series with the same strings.
public enum FuelPriceArea: String, Codable, Sendable, CaseIterable {
    case us
    case padd1, padd1A, padd1B, padd1C, padd2, padd3, padd4, padd5
    case westCoastLessCalifornia
    /// The state series: gasoline has these nine, diesel California only.
    case california = "CA", colorado = "CO", florida = "FL", massachusetts = "MA", minnesota = "MN", newYork = "NY", ohio = "OH",
         texas = "TX", washington = "WA"

    /// EIA's own name for the area, as its RSS file writes it; the weekly tables write the regions with their number,
    /// "Rocky Mountain (PADD 4)".
    public var name: String {
        switch self {
        case .us: "U.S."
        case .padd1: "East Coast"
        case .padd1A: "New England"
        case .padd1B: "Central Atlantic"
        case .padd1C: "Lower Atlantic"
        case .padd2: "Midwest"
        case .padd3: "Gulf Coast"
        case .padd4: "Rocky Mountain"
        case .padd5: "West Coast"
        case .westCoastLessCalifornia: "West Coast less California"
        case .california: "California"
        case .colorado: "Colorado"
        case .florida: "Florida"
        case .massachusetts: "Massachusetts"
        case .minnesota: "Minnesota"
        case .newYork: "New York"
        case .ohio: "Ohio"
        case .texas: "Texas"
        case .washington: "Washington"
        }
    }
}

/// A grade with a weekly retail price series. The raw strings are those of `IterCosts.Vehicle.FuelGrade`.
public enum FuelPriceGrade: String, Codable, Sendable, CaseIterable {
    case regular, midgrade, premium, diesel
}

/// One weekly average retail price, as the source published it.
public struct FuelPrice: Codable, Hashable, Sendable {
    public var area: FuelPriceArea
    public var grade: FuelPriceGrade
    /// Thousandths of a dollar per gallon.
    public var priceMilli: Int
    /// The Monday the price is for, as midnight UTC of the publisher's date.
    public var week: Date
    /// The day the file says it was published, as midnight UTC of the publisher's date (read it in UTC, like `week`); nil when
    /// the file does not state one plainly or states one before `week` or more than 10 days after it. The price stands either way.
    public var published: Date?

    public init(area: FuelPriceArea, grade: FuelPriceGrade, priceMilli: Int, week: Date, published: Date?) {
        self.area = area
        self.grade = grade
        self.priceMilli = priceMilli
        self.week = week
        self.published = published
    }
}

/// Weekly regional retail fuel prices, asked only while a trip's costs are being worked out.
public protocol FuelPriceProviding: SourceDescribing {
    /// The latest figure for each area that has one for `grade`, each with its own week and publication date. Figures of one
    /// grade may be of different weeks: an area the newest file lacks, or gave badly, keeps its older figure beside the others'
    /// newer ones. Compare weeks within a grade: in the chain of areas for a leg (state, sub-region, PADD, U.S.) a figure
    /// older than its grade's newest week is not this week's, and the chain moves to its next step. Fetches only when the
    /// grade's newest kept week is missing or 7 days old or more, no answer for it was unusable in the last 6 hours and no
    /// attempt got no answer in the last 60 seconds; otherwise, and after any failed fetch, answers with what it keeps, however
    /// old (the caller decides what is too old). Never throws: an area without a figure is absent, which is normal (the caller
    /// takes its next price).
    func prices(for grade: FuelPriceGrade) async -> [FuelPrice]
}
