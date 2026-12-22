import Foundation
import Testing
import IterCosts

/// The formats of DESIGN 6.1 and 6.6 (PLAN 2.8.1), one test each, in en_US so that they read the same on any machine. The unknown is "–" (U+2013) in all of them.
@Suite struct CostsTextTests {
    let en = Locale(identifier: "en_US")

    @Test func aDistanceInATripShowsTenthsOfAMile() {
        for (tenths, text) in [(1750, "175.0 mi"), (5012, "501.2 mi"), (2334, "233.4 mi"), (1053, "105.3 mi"), (5, "0.5 mi"), (0, "0.0 mi"), (100, "10.0 mi"),
                               (12_345, "1,234.5 mi")] {
            #expect(CostsText.distance(miles: tenths, kilometers: nil, unit: .miles, locale: en) == text, "\(tenths)")
        }
        #expect(CostsText.distance(miles: nil, kilometers: 2816, unit: .miles, locale: en) == "–")
        #expect(CostsText.unknown.unicodeScalars.map(\.value) == [0x2013] as [UInt32])
    }

    @Test func aDistanceInAMetricRegionShowsTenthsOfAKilometer() {
        // DESIGN 6.1: "281.6 km". The same leg in both units, from the leaves the arithmetic gives (281,635 m is 175.0 mi and 281.6 km).
        let montana = MontanaTrip()
        let leg = montana.summary(tripPrice: tripPrice(3098)).legs[0]
        #expect([leg.tenthsOfMiles, leg.tenthsOfKilometers] == [1750, 2816] as [Int?])
        #expect(CostsText.distance(miles: leg.tenthsOfMiles, kilometers: leg.tenthsOfKilometers, unit: .kilometers, locale: en) == "281.6 km")
        #expect(CostsText.distance(miles: leg.tenthsOfMiles, kilometers: leg.tenthsOfKilometers, unit: .miles, locale: en) == "175.0 mi")
        #expect(CostsText.distance(miles: 5012, kilometers: 8066, unit: .kilometers, locale: en) == "806.6 km")
        #expect(CostsText.distance(miles: 1750, kilometers: nil, unit: .kilometers, locale: en) == "–")
        // The separator follows the locale, the unit does not.
        #expect(CostsText.distance(miles: 1750, kilometers: 2816, unit: .kilometers, locale: Locale(identifier: "de_DE")) == "281,6 km")
        #expect(CostsText.distance(miles: 1750, kilometers: 2816, unit: .miles, locale: Locale(identifier: "de_DE")) == "175,0 mi")
    }

    @Test func theUnitFollowsTheRegionsMeasurementSystem() {
        let units = ["en_US", "en_GB", "de_DE", "fr_FR", "ja_JP"].map { DistanceUnit(locale: Locale(identifier: $0)) }
        #expect(units == [.miles, .miles, .kilometers, .kilometers, .kilometers])
    }

    @Test func energyIsGallonsOrKilowattHoursToTheTenth() {
        #expect(CostsText.energy(tenths: 55, unit: .gallons, locale: en) == "5.5 gal")
        #expect(CostsText.energy(tenths: 157, unit: .gallons, locale: en) == "15.7 gal")
        #expect(CostsText.energy(tenths: 84, unit: .gallons, locale: en) == "8.4 gal")
        #expect(CostsText.energy(tenths: 438, unit: .kilowattHours, locale: en) == "43.8 kWh")
        #expect(CostsText.energy(tenths: 0, unit: .gallons, locale: en) == "0.0 gal")
        // No vehicle, or no figure: unknown, whichever is missing.
        #expect(CostsText.energy(tenths: 55, unit: nil, locale: en) == "–")
        #expect(CostsText.energy(tenths: nil, unit: .gallons, locale: en) == "–")
    }

    @Test func moneyIsDollarsAndCents() {
        for (cents, text) in [(1704, "$17.04"), (4864, "$48.64"), (18_900, "$189.00"), (23_764, "$237.64"), (2262, "$22.62"), (0, "$0.00"), (5, "$0.05"),
                              (123_456, "$1,234.56")] {
            #expect(CostsText.money(cents: cents, locale: en) == text, "\(cents)")
        }
        #expect(CostsText.money(cents: nil, locale: en) == "–")
    }

    @Test func aPriceIsShownToThreeDecimals() {
        for (milli, text) in [(3098, "$3.098"), (3199, "$3.199"), (3100, "$3.100"), (160, "$0.160"), (0, "$0.000"), (10_000, "$10.000")] {
            #expect(CostsText.price(milli: milli, locale: en) == text, "\(milli)")
        }
        #expect(CostsText.price(milli: nil, locale: en) == "–")
    }

    @Test func aPriceStandingAloneCarriesItsUnit() {
        #expect(CostsText.price(milli: 3098, per: .gallons, locale: en) == "$3.098 per gallon")
        #expect(CostsText.price(milli: 160, per: .kilowattHours, locale: en) == "$0.160 per kWh")
        #expect(CostsText.price(milli: nil, per: .gallons, locale: en) == "–")
    }

    @Test func economyIsShownExactlyAsTheArithmeticUsesIt() {
        // Up to two decimals, trailing zeros dropped: the screen never shows a figure the arithmetic did not use.
        for (value, text) in [(32.0, "32"), (31.5, "31.5"), (4.32, "4.32"), (27.25, "27.25"), (27.456, "27.46"), (27.1, "27.1"), (4.4, "4.4"),
                              (27.125, "27.13"), (0.01, "0.01"), (200.0, "200")] {
            #expect(CostsText.mpg(value, locale: en) == text, "\(value)")
        }
        // What the arithmetic calls unknown is a dash here too.
        for value in [nil, 0, -1, Double.nan, Double.infinity, 10_001] as [Double?] { #expect(CostsText.mpg(value, locale: en) == "–", "\(String(describing: value))") }
        #expect(CostsText.economy(32, unit: .gallons, locale: en) == "32 mpg")
        #expect(CostsText.economy(31.5, unit: .gallons, locale: en) == "31.5 mpg")
        #expect(CostsText.economy(25.5, unit: .kilowattHours, locale: en) == "25.5 kWh/100 mi")
        #expect([CostsText.economy(nil, unit: .gallons, locale: en), CostsText.economy(32, unit: nil, locale: en)] == ["–", "–"])
    }

    @Test func theSourceOfAPriceIsNamedWithItsDate() {
        let clock = MontanaTrip.now
        func text(_ source: LegPrice.Source, now: Date = clock, in zone: TimeZone = MontanaTrip.denver) -> String? {
            CostsText.sourceText(source, now: now, timeZone: zone, locale: en)
        }
        let stop = LegPrice.Source.fuelStop(stopID: UUID(), name: "Libby", setAt: MontanaTrip.typedAt)
        #expect(text(stop) == "Libby, entered Jun 11")
        #expect(text(.trip(setAt: MontanaTrip.typedAt)) == "Your price, entered Jun 11")
        #expect(text(.regional(rockyMountain3098, isStale: false)) == "EIA Rocky Mountain average, week of Jun 7")
        #expect(text(.regional(rockyMountain3098, isStale: true)) == "EIA Rocky Mountain average, week of Jun 7, latest available")
        #expect(text(.pending) == "Finding the regional price…")
        #expect(text(LegPrice.Source.none) == nil)
        // The year only when it is not the current year (DESIGN 6.1): the week of Dec 14, 2026 and a price entered on Dec 21, 2026, read on Jun 12, 2027.
        let december = RegionalAverage(area: .padd4, grade: .regular, priceMilli: 3098, week: Date(timeIntervalSince1970: 1_797_206_400))
        #expect(text(.regional(december, isStale: true)) == "EIA Rocky Mountain average, week of Dec 14, 2026, latest available")
        #expect(text(.trip(setAt: Date(timeIntervalSince1970: 1_797_854_400))) == "Your price, entered Dec 21, 2026")
        // "The current year" is read in the zone the date is read in: Dec 31, 2026 11:00 AM in Denver, seen at 8:00 PM there, which is already 2027 in UTC.
        let lateDecember = LegPrice.Source.trip(setAt: Date(timeIntervalSince1970: 1_798_740_000)), newYear = Date(timeIntervalSince1970: 1_798_772_400)
        #expect(text(lateDecember, now: newYear) == "Your price, entered Dec 31")
        #expect(text(lateDecember, now: newYear, in: .gmt) == "Your price, entered Dec 31, 2026")
        // A time he typed is read where he is; EIA's Monday is read in UTC, so it is the same date for everyone. 2027-06-11 12:00 UTC is
        // the 11th in Honolulu (2:00 AM); Monday the 7th at 00:00 UTC is Sunday the 6th there, and still reads as the 7th when it is a week.
        let honolulu = TimeZone(identifier: "Pacific/Honolulu")!
        #expect(text(.trip(setAt: MontanaTrip.typedAt), in: honolulu) == "Your price, entered Jun 11")
        #expect(text(.regional(rockyMountain3098, isStale: false), in: honolulu) == "EIA Rocky Mountain average, week of Jun 7")
        #expect(text(.trip(setAt: MontanaTrip.week), in: honolulu) == "Your price, entered Jun 6")
        #expect(text(.trip(setAt: MontanaTrip.week), in: .gmt) == "Your price, entered Jun 7")
    }

    @Test func aDriveRowsFuelLineIsAlwaysOneForm() {
        let leg = LegCosts(tenthsOfMiles: 896, energyTenths: 28, fuelCents: 867, priceMilli: 3098, tenthsOfKilometers: 1442)
        #expect(CostsText.driveFuel(leg, unit: .gallons, locale: en) == "2.8 gal · $8.67 at $3.098")
        // Libby's leg of the Montana trip, as the arithmetic gives it: 28 tenths of a gallon, 28 × 3098 = 86,744 -> 867 cents.
        let montana = MontanaTrip()
        let legs = montana.summary(tripPrice: tripPrice(3098)).legs
        #expect(legs[2] == leg)
        #expect(legs.map { CostsText.driveFuel($0, unit: .gallons, locale: en) } == [
            "5.5 gal · $17.04 at $3.098", "1.8 gal · $5.58 at $3.098", "2.8 gal · $8.67 at $3.098", "3.3 gal · $10.22 at $3.098", "2.3 gal · $7.13 at $3.098"] as [String?])
        // Another price on the same row changes only the figures; an electric vehicle has the same form.
        #expect(CostsText.driveFuel(LegCosts(tenthsOfMiles: 1053, energyTenths: 33, fuelCents: 1056, priceMilli: 3199, tenthsOfKilometers: 1695), unit: .gallons, locale: en)
            == "3.3 gal · $10.56 at $3.199")
        #expect(CostsText.driveFuel(LegCosts(tenthsOfMiles: 1750, energyTenths: 438, fuelCents: 701, priceMilli: 160, tenthsOfKilometers: 2816), unit: .kilowattHours, locale: en)
            == "43.8 kWh · $7.01 at $0.160")
        // With no price the gallons stand alone with the reason; with no vehicle, or while the drive loads, there is no line.
        #expect(CostsText.driveFuel(LegCosts(tenthsOfMiles: 896, energyTenths: 28, fuelCents: nil, priceMilli: nil, tenthsOfKilometers: 1442), unit: .gallons, locale: en) == "2.8 gal · no price")
        let loading = LegCosts(tenthsOfMiles: nil, energyTenths: nil, fuelCents: nil, priceMilli: nil, tenthsOfKilometers: nil)
        #expect(CostsText.driveFuel(loading, unit: .gallons, locale: en) == nil)
        #expect(CostsText.driveFuel(leg, unit: nil, locale: en) == nil)
    }

    @Test func theLegsASourcePricesAreNumberedAsRanges() {
        #expect(CostsText.legRanges([4...5]) == "legs 4–5")
        #expect(CostsText.legRanges([1...5]) == "legs 1–5")
        #expect(CostsText.legRanges([3...3]) == "leg 3")
        #expect(CostsText.legRanges([1...2, 4...4]) == "legs 1–2, 4")
        #expect(CostsText.legRanges([1...1, 3...3]) == "legs 1, 3")
    }

    @Test func theGasPriceLineNamesOneSourceOrCountsSeveral() {
        // DESIGN 6.6, R7-2: one source for the level: "Gas price  EIA Rocky Mountain average, week of Jun 7"; several: "Gas prices  2 sources".
        let montana = MontanaTrip()
        let libby = StopPrice(stopID: montana.libby.id, name: "Libby", milli: 3199, grade: nil, setAt: MontanaTrip.typedAt)
        func line(_ prices: [LegPrice]) -> [String]? {
            CostsText.gasPrice(prices, now: MontanaTrip.now, timeZone: MontanaTrip.denver, locale: en).map { [$0.label, $0.value] }
        }
        #expect(line(montana.prices(averages: [rockyMountain3098])) == ["Gas price", "EIA Rocky Mountain average, week of Jun 7"])
        #expect(line(montana.prices(tripPrice: tripPrice(3098))) == ["Gas price", "Your price, entered Jun 11"])
        #expect(line(montana.prices(stopPrices: [libby], averages: [rockyMountain3098])) == ["Gas prices", "2 sources"])
        #expect(line(montana.prices(stopPrices: [libby], tripPrice: tripPrice(3098))) == ["Gas prices", "2 sources"])
        // Sources are counted among the priced legs: Libby's price alone prices two legs, and the three before it have none.
        #expect(line(montana.prices(stopPrices: [libby])) == ["Gas price", "Libby, entered Jun 11"])
        #expect(line(montana.prices()) == nil && line([]) == nil)
        // Loading with nothing cached: 6.6's words, on the line, whether every leg is waiting or some are priced and the others wait (then the
        // priced source is named, and the waiting legs say so on their own rows).
        #expect(line(montana.prices(isFetching: true)) == ["Gas price", "Finding the regional price…"])
        #expect(line(montana.prices(stopPrices: [libby], isFetching: true)) == ["Gas price", "Libby, entered Jun 11"])
        #expect(line(montana.prices(tripPrice: tripPrice(3098), isFetching: true)) == ["Gas price", "Your price, entered Jun 11"])
        // "latest available" attaches to the source wherever it is named.
        let stale = RegionalAverage(area: .padd4, grade: .regular, priceMilli: 3098, week: MontanaTrip.week.addingTimeInterval(-14 * 86_400))
        #expect(line(montana.prices(averages: [stale])) == ["Gas price", "EIA Rocky Mountain average, week of May 24, latest available"])
    }

    @Test func eachSourceOfSummarysBlockIsOnTwoLinesInOneForm() {
        // DESIGN 2.12: "Your price · $3.098" over "entered Jun 11 · legs 1–3", "Libby · $3.199" over "entered Jun 11 · legs 4–5", and the average's
        // "EIA Rocky Mountain average · $3.098" over "week of Jun 7 · legs 1–5".
        let montana = MontanaTrip()
        let libby = StopPrice(stopID: montana.libby.id, name: "Libby", milli: 3199, grade: nil, setAt: MontanaTrip.typedAt)
        func rows(_ prices: [LegPrice]) -> [[String]] {
            FuelPriceResolver.groups(of: prices).compactMap {
                CostsText.sourceRow($0, now: MontanaTrip.now, timeZone: MontanaTrip.denver, locale: en).map { [$0.title, $0.detail] }
            }
        }
        #expect(rows(montana.prices(averages: [rockyMountain3098])) == [["EIA Rocky Mountain average · $3.098", "week of Jun 7 · legs 1–5"]])
        #expect(rows(montana.prices(stopPrices: [libby], tripPrice: tripPrice(3098)))
                == [["Your price · $3.098", "entered Jun 11 · legs 1–3"], ["Libby · $3.199", "entered Jun 11 · legs 4–5"]])
        // Montana with Libby priced and no price of his own (frame 20).
        #expect(rows(montana.prices(stopPrices: [libby], averages: [rockyMountain3098]))
                == [["EIA Rocky Mountain average · $3.098", "week of Jun 7 · legs 1–3"], ["Libby · $3.199", "entered Jun 11 · legs 4–5"]])
        // A source used in two stretches lists both, in trip order; no source, no row.
        let stale = RegionalAverage(area: .padd4, grade: .regular, priceMilli: 3098, week: MontanaTrip.week.addingTimeInterval(-14 * 86_400))
        #expect(rows(montana.prices(averages: [stale])) == [["EIA Rocky Mountain average · $3.098", "week of May 24, latest available · legs 1–5"]])
        #expect(rows(montana.prices()).isEmpty)
    }

    @Test func theCreditForEIAsFigureCarriesItsPublicationDate() {
        // A week published on Tuesday Jun 8, 2027 (a UTC date, as the week is); published days are read with their weekday.
        let published = RegionalAverage(area: .padd4, grade: .regular, priceMilli: 3098, week: MontanaTrip.week, published: Date(timeIntervalSince1970: 1_812_412_800))
        #expect(CostsText.eiaCredit(published, now: MontanaTrip.now, locale: en) == "Source: U.S. Energy Information Administration, published Tue, Jun 8")
        // Not the current year: the year follows, as for any stamp.
        let last = RegionalAverage(area: .padd4, grade: .regular, priceMilli: 3098, week: Date(timeIntervalSince1970: 1_797_206_400),
                                   published: Date(timeIntervalSince1970: 1_797_292_800))
        #expect(CostsText.eiaCredit(last, now: MontanaTrip.now, locale: en) == "Source: U.S. Energy Information Administration, published Tue, Dec 15, 2026")
        // The source did not say: the credit is the name alone.
        #expect(CostsText.eiaCredit(rockyMountain3098, now: MontanaTrip.now, locale: en) == "Source: U.S. Energy Information Administration")
    }

    @Test func aSkippedPriceSaysWhatItWasTypedFor() {
        let trip = SkippedPrice(origin: .trip, milli: 3098, grade: .regular)
        #expect(CostsText.skippedText(trip, locale: en) == "Your $3.098 was for Regular")
        let stop = SkippedPrice(origin: .fuelStop(stopID: UUID(), name: "Libby"), milli: 3199, grade: .premium)
        #expect(CostsText.skippedText(stop, locale: en) == "$3.199 was for Premium")
        #expect(CostsText.skippedText(SkippedPrice(origin: .trip, milli: 3599, grade: .diesel), locale: en) == "Your $3.599 was for Diesel")
    }

    @Test func theLodgingCaptionCountsNightsWithAStay() {
        #expect(CostsText.lodgingCaption(nights: 2, unpriced: 2) == "2 nights · 2 unpriced")
        #expect(CostsText.lodgingCaption(nights: 3, unpriced: 1) == "3 nights · 1 unpriced")
        #expect(CostsText.lodgingCaption(nights: 1, unpriced: 1) == "1 night · 1 unpriced")
        #expect(CostsText.lodgingCaption(nights: 2, unpriced: 0) == "2 nights")
        #expect(CostsText.lodgingCaption(nights: 1, unpriced: 0) == "1 night")
    }

    @Test func aDayWithSomeLegsUnpricedSaysHowMany() {
        #expect(CostsText.legsPriced(2, of: 3) == "2 of 3 legs priced")
        #expect(CostsText.legsPriced(4, of: 5) == "4 of 5 legs priced")
        #expect(CostsText.legsPriced(0, of: 1) == "0 of 1 leg priced")
    }
}
