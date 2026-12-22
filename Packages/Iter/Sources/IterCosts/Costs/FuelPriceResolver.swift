import Foundation

/// A weekly average price for one EIA area and grade, as the source layer parsed it (EIA: a government figure in the public domain, not
/// Apple Maps data). The resolver never fetches it; the raw strings of `area` and `grade` are how the two sides name the same series.
public struct RegionalAverage: Hashable, Sendable {
    public let area: EIAArea
    public let grade: Vehicle.FuelGrade
    public let priceMilli: Int
    /// The Monday the price is for, as midnight UTC of EIA's date: the text reads it in UTC, so it never moves with the reader's zone.
    public let week: Date
    /// The day EIA published it (a Tuesday, or the Wednesday after a Monday holiday), the same way; nil when the source did not say.
    public let published: Date?

    public init(area: EIAArea, grade: Vehicle.FuelGrade, priceMilli: Int, week: Date, published: Date? = nil) {
        self.area = area
        self.grade = grade
        self.priceMilli = priceMilli
        self.week = week
        self.published = published
    }
}

/// A price he typed that was passed over because it was typed for another grade than the vehicle's.
public struct SkippedPrice: Hashable, Sendable {
    public enum Origin: Hashable, Sendable {
        case trip
        case fuelStop(stopID: UUID, name: String)
    }

    public let origin: Origin
    public let milli: Int
    /// The grade it was typed for.
    public let grade: Vehicle.FuelGrade

    public init(origin: Origin, milli: Int, grade: Vehicle.FuelGrade) {
        self.origin = origin
        self.milli = milli
        self.grade = grade
    }
}

/// The price a leg is costed at and where it comes from (PLAN 2.13.2), for the texts of `CostsText`.
public struct LegPrice: Hashable, Sendable {
    public enum Source: Hashable, Sendable {
        // Equal sources print the same words (`CostsText.sourceText`): the same stop's entry, the trip's price, or the same average with the
        // same "latest available". Two different stops that print the same words ("Libby, entered Jun 11") stay distinct: they may price at
        // different figures.
        /// His price at a fuel stop, which prices every leg from there to the next fuel stop he priced.
        case fuelStop(stopID: UUID, name: String, setAt: Date)
        /// His price for the trip.
        case trip(setAt: Date)
        /// An EIA weekly average; `isStale` from day 10 after its Monday, when a newer one is out and was not had ("latest available").
        case regional(RegionalAverage, isStale: Bool)
        /// The regional averages are being fetched and none is cached.
        case pending
        case none
    }

    /// Thousandths of a dollar per gallon, or per kWh for an electric vehicle; nil is unknown, never 0.
    public let priceMilli: Int?
    public let source: Source
    /// The typed prices passed over for this leg because of their grade, nearest first, for "Your $3.098 was for Regular".
    public let skippedForGrade: [SkippedPrice]

    public init(priceMilli: Int?, source: Source, skippedForGrade: [SkippedPrice]) {
        self.priceMilli = priceMilli
        self.source = source
        self.skippedForGrade = skippedForGrade
    }
}

/// A source, the price it gives, and the legs it prices, by 1-based leg number as ranges: "legs 4–5". See `FuelPriceResolver.groups(of:)`.
public struct SourceLegs: Hashable, Sendable {
    public let source: LegPrice.Source
    /// The price of each of those legs: one source gives one price.
    public let priceMilli: Int
    public let legs: [ClosedRange<Int>]

    public init(source: LegPrice.Source, priceMilli: Int, legs: [ClosedRange<Int>]) {
        self.source = source
        self.priceMilli = priceMilli
        self.legs = legs
    }
}

/// A price he typed at a fuel stop.
public struct StopPrice: Hashable, Sendable {
    public let stopID: UUID
    public let name: String
    public let milli: Int
    /// What it was typed for; nil is "whatever the vehicle uses", and applies.
    public let grade: Vehicle.FuelGrade?
    public let setAt: Date

    public init(stopID: UUID, name: String, milli: Int, grade: Vehicle.FuelGrade?, setAt: Date) {
        self.stopID = stopID
        self.name = name
        self.milli = milli
        self.grade = grade
        self.setAt = setAt
    }
}

/// Which price each leg is costed at, and why. Pure: his prices, the averages and "now" all come in.
public enum FuelPriceResolver {
    /// EIA dates a figure by its Monday and publishes it on Tuesday, or Wednesday after a Monday holiday, so the current figure is up to
    /// 9 whole days old: only from day 10 is a newer one overdue and this one "latest available".
    private static let lateFrom: TimeInterval = 10 * 86_400
    /// The last figure a failed fetch left is used through day 35 (PLAN 2.13.5); from day 36 it is not.
    private static let unusedFrom: TimeInterval = 36 * 86_400

    /// The sources in use among a trip's (or a day's) legs, in order of first use, each with its price and the numbers of the legs it prices
    /// (Summary's block, the Gas price line). A leg with no price, or still loading, is in no group: sources are counted among the priced legs.
    /// "The same" is `LegPrice.Source`'s equality.
    public static func groups(of legs: [LegPrice]) -> [SourceLegs] {
        var found: [(source: LegPrice.Source, milli: Int, numbers: [Int])] = []
        for (index, leg) in legs.enumerated() {
            guard let milli = leg.priceMilli else { continue }
            if let at = found.firstIndex(where: { $0.source == leg.source }) { found[at].numbers.append(index + 1) } else { found.append((source: leg.source, milli: milli, numbers: [index + 1])) }
        }
        return found.map { group in
            SourceLegs(source: group.source, priceMilli: group.milli, legs: group.numbers.reduce(into: [ClosedRange<Int>]()) { ranges, number in
                if let last = ranges.last, last.upperBound + 1 == number { ranges[ranges.count - 1] = last.lowerBound...number } else { ranges.append(number...number) }
            })
        }
    }

    /// The one source that covers every fuel figure of a level (the trip, a day), which that level names once (DESIGN 6.6, R7-2): exactly one
    /// group among its priced legs. nil with several sources, or none; a leg with no price has no figure, so it does not count.
    public static func sharedSource(of legs: [LegPrice]) -> LegPrice.Source? {
        let found = groups(of: legs)
        return found.count == 1 ? found[0].source : nil
    }

    /// One `LegPrice` per leg, in trip order, for `vehicle` (no vehicle, no energy to cost: no price). The order is 2.13.2's:
    /// 1. his price at the last fuel stop at or before the leg's start, earlier days included (a stop priced for another grade is passed
    ///    over, and the leg takes order 2: it does not reach back to an earlier stop, DESIGN 6.6);
    /// 2. the trip's own price;
    /// 3. the regional average of the most specific area that has one this week for the leg's start (`FuelRegions.areas`), of the vehicle's
    ///    grade: this week is the newest week of the grade's averages, so an area with only an older week falls to the next step; and
    ///    through day 35 after its Monday at `now` (whole days, read in UTC); none yet and `isFetching`: `.pending`;
    /// 4. none.
    /// A typed price whose grade is not the vehicle's is kept, passed over, and reported in `skippedForGrade` (nearest first). An electric vehicle has orders 2 and 4 only (kWh): fuel stop prices are gasoline, and EIA has no electricity series.
    /// The chosen figure is passed on as it is; `TripCosts` decides whether it is plausible.
    /// - `legEnds`: the stop each leg arrives at (`TripDriveItem.toStopID`). A leg leaves from the stop before that one in `stopOrder`,
    ///   and the first leg from the start place, which has no stop price.
    /// - `legStates`: the two-letter US state of the place each leg leaves from (its start, 2.13.2 order 3); nil outside the US. Same order
    ///   as `legEnds`; a leg past the end of this array has none.
    /// - `stopOrder`: the trip's stops in trip order. `stopPrices`: the fuel stops he priced; one not in `stopOrder` (skipped) counts for nothing.
    /// - `tripPrice`: his price for the vehicle's energy: his gas price, or for an electric vehicle his electricity price.
    /// - `averages`: every average fetched; those of another grade count for nothing.
    public static func resolve(legEnds: [UUID], legStates: [String?], stopOrder: [UUID], stopPrices: [StopPrice],
                               tripPrice: (milli: Int, grade: Vehicle.FuelGrade?, setAt: Date)?, averages: [RegionalAverage],
                               isFetching: Bool, vehicle: Vehicle?, now: Date) -> [LegPrice] {
        guard let vehicle else { return legEnds.map { _ in LegPrice(priceMilli: nil, source: .none, skippedForGrade: []) } }
        let electric = vehicle.kind == .electric
        let grade: Vehicle.FuelGrade = electric ? .electricity : vehicle.fuelGrade
        let priced = stopPrices.compactMap { typed in stopOrder.firstIndex(of: typed.stopID).map { (position: $0, typed: typed) } }
            .sorted { $0.position > $1.position }
        // "This week" is the newest week among the grade's averages: after a partial failure an area may have only an older week, and its step
        // then has no figure this week and the chain falls to the next. Only when no area has a newer week do the older figures stand.
        let newest = averages.filter { $0.grade == grade }.map(\.week).max()
        let current = averages.filter { $0.grade == grade && $0.week == newest && now.timeIntervalSince($0.week) < unusedFrom }
        return legEnds.enumerated().map { index, end -> LegPrice in
            var skipped: [SkippedPrice] = []
            func result(_ milli: Int?, _ source: LegPrice.Source) -> LegPrice { LegPrice(priceMilli: milli, source: source, skippedForGrade: skipped) }
            if !electric, let position = stopOrder.firstIndex(of: end), let latest = priced.first(where: { $0.position < position })?.typed {
                if let other = latest.grade, other != grade {
                    skipped.append(SkippedPrice(origin: .fuelStop(stopID: latest.stopID, name: latest.name), milli: latest.milli, grade: other))
                } else {
                    return result(latest.milli, .fuelStop(stopID: latest.stopID, name: latest.name, setAt: latest.setAt))
                }
            }
            if let trip = tripPrice {
                if let other = trip.grade, other != grade {
                    skipped.append(SkippedPrice(origin: .trip, milli: trip.milli, grade: other))
                } else {
                    return result(trip.milli, .trip(setAt: trip.setAt))
                }
            }
            let areas = FuelRegions.areas(stateCode: index < legStates.count ? legStates[index] : nil, grade: grade)
            for area in areas {
                if let average = current.first(where: { $0.area == area }) {
                    return result(average.priceMilli, .regional(average, isStale: now.timeIntervalSince(average.week) >= lateFrom))
                }
            }
            return result(nil, isFetching && !areas.isEmpty ? .pending : .none)
        }
    }
}
