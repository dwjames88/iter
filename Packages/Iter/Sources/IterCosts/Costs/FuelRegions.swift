/// The EIA weekly series a regional price can come from (SOURCES-TERMS Part 2, 2b and 2g). The raw strings are the contract with the source
/// layer: it names the series of each figure it parses with them. `name` is EIA's own name for the series, as its files print it.
public enum EIAArea: String, CaseIterable, Hashable, Sendable {
    case us
    case padd1, padd1A, padd1B, padd1C, padd2, padd3, padd4, padd5
    case westCoastLessCalifornia
    /// The state series: gasoline has these nine, diesel California only (`FuelRegions.published`).
    case california = "CA", colorado = "CO", florida = "FL", massachusetts = "MA", minnesota = "MN", newYork = "NY", ohio = "OH",
         texas = "TX", washington = "WA"

    /// EIA's name for the area, character for character: the RSS file's, which the weekly tables repeat without their "(PADD 4)" suffix.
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

/// Which series stand for a US state, most specific first.
public enum FuelRegions {
    /// The areas EIA carries a figure for, by grade: the real files of 2026-12-14 (gas_diesel_rss.xml for regular and diesel, the two weekly
    /// tables for midgrade and premium), which all carry the same 19 areas for gasoline and 11 for diesel. A chain holds only these.
    private static let published: [Vehicle.FuelGrade: Set<EIAArea>] = [
        .regular: gasoline, .midgrade: gasoline, .premium: gasoline,
        .diesel: [.us, .padd1, .padd1A, .padd1B, .padd1C, .padd2, .padd3, .padd4, .padd5, .westCoastLessCalifornia, .california],
    ]
    private static let gasoline = Set(EIAArea.allCases)

    /// The series with the states each stands for, most specific first (EIA's PADD table, SOURCES-TERMS 2g: the PADD rows hold the 50 states
    /// and DC, 51). A state's chain is the rows that hold it, kept where the grade has the series, then the U.S. If the sub-regions are refused
    /// (ask A17, accepted 23:34Z), delete the four rows marked A17 and the four `EIAArea` cases they use.
    private static let series: [(area: EIAArea, states: [String])] = [
        (.california, ["CA"]), (.colorado, ["CO"]), (.florida, ["FL"]), (.massachusetts, ["MA"]), (.minnesota, ["MN"]), (.newYork, ["NY"]),
        (.ohio, ["OH"]), (.texas, ["TX"]), (.washington, ["WA"]),
        (.padd1A, ["CT", "ME", "MA", "NH", "RI", "VT"]),                        // A17
        (.padd1B, ["DE", "DC", "MD", "NJ", "NY", "PA"]),                        // A17
        (.padd1C, ["FL", "GA", "NC", "SC", "VA", "WV"]),                        // A17
        (.westCoastLessCalifornia, ["AK", "AZ", "HI", "NV", "OR", "WA"]),       // A17
        (.padd1, ["CT", "ME", "MA", "NH", "RI", "VT", "DE", "DC", "MD", "NJ", "NY", "PA", "FL", "GA", "NC", "SC", "VA", "WV"]),
        (.padd2, ["IL", "IN", "IA", "KS", "KY", "MI", "MN", "MO", "NE", "ND", "SD", "OH", "OK", "TN", "WI"]),
        (.padd3, ["AL", "AR", "LA", "MS", "NM", "TX"]),
        (.padd4, ["CO", "ID", "MT", "UT", "WY"]),
        (.padd5, ["AK", "AZ", "CA", "HI", "NV", "OR", "WA"]),
    ]

    /// The series to try for a leg that starts in `stateCode`, for `grade`, most specific first, ending with the U.S.; the caller takes the
    /// first that has a figure this week, so a step with none falls to the next, never to another grade. No state code (outside the US), a
    /// code that is not one of the 51, and electricity (EIA has no weekly series) get none: never the U.S. average in place of a region that
    /// is not known.
    public static func areas(stateCode: String?, grade: Vehicle.FuelGrade) -> [EIAArea] {
        guard let state = stateCode?.uppercased(), let carried = published[grade] else { return [] }
        let chain = series.filter { $0.states.contains(state) && carried.contains($0.area) }.map(\.area)
        return chain.isEmpty ? [] : chain + [.us]
    }
}
