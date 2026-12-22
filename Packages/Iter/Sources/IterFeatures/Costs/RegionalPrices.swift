import IterCosts
import IterSources

/// Where a trip's cost model gets the EIA weekly averages (DESIGN 6.6). We store none: the source layer caches them (DESIGN 1.7).
public enum RegionalPrices: Sendable {
    /// The source is switched off (R9-1): nothing is requested and nothing kept is used.
    case off
    /// Fixed figures: the sample's seeded week (X12), and tests.
    case seeded([RegionalAverage])
    /// E2's provider, wired in wave 2R; it spaces its own requests.
    case live(any FuelPriceProviding)
}
