import Foundation
import Testing
import IterCosts
@testable import IterFeatures

/// The words and spoken sentences of `CostsWords` against DESIGN's examples (sections 2.4, 4.4, 4.6, 6.6 and 9).
@Suite struct CostsWordsTests {
    @Test func aPairIsSpokenLabelValueCaption() {
        // DESIGN 9 (R12-8): "Fuel, 48 dollars 64 cents, 15.7 gallons"; the pair names no price.
        let caption = CostsWords.spokenEnergy(tenths: 157, unit: .gallons)
        #expect(CostsWords.pairSpoken(label: CostsWords.fuel, value: CostsWords.spokenMoney(cents: 4864), caption: caption)
                == "Fuel, 48 dollars 64 cents, 15.7 gallons")
        #expect(CostsWords.pairSpoken(label: CostsWords.total, value: CostsWords.spokenMoney(cents: 23_764), caption: nil)
                == "Total, 237 dollars 64 cents")
        #expect(CostsWords.pairSpoken(label: CostsWords.fuel, value: CostsWords.spokenMoney(cents: nil), caption: "15.7 gallons, 4 of 5 legs priced")
                == "Fuel, no data, 15.7 gallons, 4 of 5 legs priced")
    }

    @Test func moneyEnergyAndPriceAreSpokenInWords() {
        let money = [1704, 18_900, 5, 101, 0].map { CostsWords.spokenMoney(cents: $0) }
        #expect(money == ["17 dollars 4 cents", "189 dollars", "5 cents", "1 dollar 1 cent", "0 dollars"] as [String])
        #expect(CostsWords.spokenEnergy(tenths: 1253, unit: .kilowattHours) == "125.3 kilowatt hours")
        #expect(CostsWords.spokenEnergy(tenths: 55, unit: nil) == CostsWords.spokenUnknown)
        // The one spoken form of a price (R12-8), for gas and per kWh alike.
        #expect(CostsWords.spokenPrice(milli: 3098, unit: .gallons) == "3 dollars 9.8 cents per gallon")
        #expect(CostsWords.spokenPrice(milli: 3100, unit: .gallons) == "3 dollars 10 cents per gallon")
        #expect(CostsWords.spokenPrice(milli: 160, unit: .kilowattHours) == "16 cents per kilowatt hour")
    }

    @Test func aDriveRowsFuelIsSpokenAsTheTimelineReadsIt() {
        let priced = LegCosts(tenthsOfMiles: 1750, energyTenths: 55, fuelCents: 1704, priceMilli: 3098, tenthsOfKilometers: 2816)
        #expect(CostsWords.driveFuelSpoken(priced, unit: .gallons, source: nil)
                == "Fuel 5.5 gallons, 17 dollars 4 cents, at 3 dollars 9.8 cents per gallon")
        let fromLibby = LegCosts(tenthsOfMiles: 1053, energyTenths: 33, fuelCents: 1056, priceMilli: 3199, tenthsOfKilometers: 1695)
        #expect(CostsWords.driveFuelSpoken(fromLibby, unit: .gallons, source: "Libby, entered Jun 11")
                == "Fuel 3.3 gallons, 10 dollars 56 cents, at 3 dollars 19.9 cents per gallon, Libby, entered Jun 11")
        let unpriced = LegCosts(tenthsOfMiles: 1750, energyTenths: 55, fuelCents: nil, priceMilli: nil, tenthsOfKilometers: 2816)
        #expect(CostsWords.driveFuelSpoken(unpriced, unit: .gallons, source: nil) == "Fuel 5.5 gallons, no price")
        // A leg whose average is being found is not "no price": the model says "Fuel 5.5 gallons, no data, Finding the regional price…"
        // (`CostsTripFetchTests.aDayWithAPricedAndAWaitingLeg`), never through this function.
        // No vehicle, or the drive still loading: the row has no fuel line, so nothing is spoken.
        #expect(CostsWords.driveFuelSpoken(priced, unit: nil, source: nil) == nil)
    }

    @Test func aPriceFieldIsSpokenAsALabelAndAValue() {
        // DESIGN 9 (R12-8): label "Gas price", value "3 dollars 9.8 cents per gallon", then "text field", the trait's words added by the
        // system. The value is `spokenPrice`, the one form.
        func spoken(_ milli: Int?, _ unit: EnergyUnit) -> String {
            let field = CostsWords.priceFieldSpoken(milli: milli, unit: unit)
            return "\(field.label) | \(field.value)"
        }
        #expect(spoken(3098, .gallons) == "Gas price | 3 dollars 9.8 cents per gallon")
        #expect(CostsWords.priceFieldSpoken(milli: 3098, unit: .gallons).value == CostsWords.spokenPrice(milli: 3098, unit: .gallons))
        #expect(spoken(3199, .gallons) == "Gas price | 3 dollars 19.9 cents per gallon")
        #expect(spoken(nil, .gallons) == "Gas price | none entered, per gallon")
        // Below a dollar, and at each field's bounds: the dollars are left out, a tenth of a cent is spoken.
        #expect(spoken(500, .gallons) == "Gas price | 50 cents per gallon")
        #expect(spoken(999, .gallons) == "Gas price | 99.9 cents per gallon")
        #expect(spoken(20_000, .gallons) == "Gas price | 20 dollars per gallon")
        #expect(spoken(160, .kilowattHours) == "Electricity price | 16 cents per kilowatt hour")
        #expect(spoken(10, .kilowattHours) == "Electricity price | 1 cent per kilowatt hour")
        #expect(spoken(nil, .kilowattHours) == "Electricity price | none entered, per kilowatt hour")
    }

    @Test func aStatTableRowIsReadAsWords() {
        let fuel = "\(CostsWords.spokenMoney(cents: 1704)), \(CostsWords.spokenEnergy(tenths: 55, unit: .gallons)) at "
            + CostsWords.spokenPrice(milli: 3098, unit: .gallons)
        let leg = CostsWords.rowSpoken(CostsWords.legSpoken(1, from: "Great Falls", to: "Logan Pass"), [
            (CostsWords.distance, CostsWords.spokenDistance(tenths: 1750, unit: .miles)),
            (CostsWords.drive, CostsWords.spokenDuration(minutes: 225)),
            (CostsWords.fuel, fuel),
        ])
        #expect(leg == "Leg 1, Great Falls to Logan Pass, Distance 175.0 miles, Drive 3 hours 45 minutes, "
                + "Fuel 17 dollars 4 cents, 5.5 gallons at 3 dollars 9.8 cents per gallon")
        let totals = CostsWords.rowSpoken(CostsWords.total, [
            (CostsWords.distance, CostsWords.spokenDistance(tenths: 5012, unit: .miles)),
            (CostsWords.driving, CostsWords.spokenDuration(minutes: 617)),
            (CostsWords.fuel, CostsWords.spokenMoney(cents: 4864)),
            (CostsWords.lodging, CostsWords.spokenMoney(cents: 18_900)),
            (CostsWords.total, CostsWords.spokenMoney(cents: 23_764)),
        ])
        #expect(totals == "Total, Distance 501.2 miles, Driving 10 hours 17 minutes, Fuel 48 dollars 64 cents, Lodging 189 dollars, "
                + "Total 237 dollars 64 cents")
        // A dash is "no data", never a dash; units in words.
        let unpriced = CostsWords.rowSpoken(CostsWords.legSpoken(2, from: "Logan Pass", to: "Lodge at Whitefish Lake"), [
            (CostsWords.distance, CostsWords.spokenDistance(tenths: nil, unit: .miles)),
            (CostsWords.drive, CostsWords.spokenDuration(minutes: nil)),
            (CostsWords.fuel, "\(CostsWords.spokenMoney(cents: nil)), \(CostsWords.noPrice)"),
        ])
        #expect(unpriced == "Leg 2, Logan Pass to Lodge at Whitefish Lake, Distance no data, Drive no data, Fuel no data, no price")
        #expect(CostsWords.spokenDistance(tenths: 2816, unit: .kilometers) == "281.6 kilometers")
        let durations = [0, 1, 7, 60, 61, 120, 314].map { CostsWords.spokenDuration(minutes: $0) }
        #expect(durations == ["0 minutes", "1 minute", "7 minutes", "1 hour", "1 hour 1 minute", "2 hours", "5 hours 14 minutes"] as [String])
    }

    /// A sum of driving is hours and minutes at any size, never days: "2 days 4 hours" would read as time elapsed, and a driving total
    /// is not. By Leg's Drive and Summary's Driving total both say it through `spokenDuration`.
    /// A whole distance in words (the fuel range warning's pieces): no separator read aloud, one mile singular.
    @Test func aWholeDistanceIsSpokenInWords() {
        let miles = [0, 1, 290, 999, 1000, 1050].map { CostsWords.spokenDistance(whole: $0, unit: .miles) }
        #expect(miles == ["0 miles", "1 mile", "290 miles", "999 miles", "1000 miles", "1050 miles"] as [String])
        let kilometers = [0, 1, 290, 1050].map { CostsWords.spokenDistance(whole: $0, unit: .kilometers) }
        #expect(kilometers == ["0 kilometers", "1 kilometer", "290 kilometers", "1050 kilometers"] as [String])
    }

    @Test func aLongDrivingTotalStaysInHours() {
        #expect(CostsWords.spokenDuration(minutes: 52 * 60 + 10) == "52 hours 10 minutes")
        #expect(CostsWords.spokenDuration(minutes: 48 * 60) == "48 hours")
        #expect(CostsWords.rowSpoken("Total", [(column: CostsWords.driving, value: CostsWords.spokenDuration(minutes: 3130))])
                == "Total, Driving 52 hours 10 minutes")
    }

    @Test func priceHereCaptions() {
        #expect(CostsWords.priceHereCaptionTyped(entered: "entered Jun 11", legs: 2) == "Entered Jun 11 · used on 2 legs")
        #expect(CostsWords.priceHereCaptionTyped(entered: "entered Jun 11", legs: 1) == "Entered Jun 11 · used on 1 leg")
        #expect(CostsWords.priceHereCaptionEmpty == "Prices every leg from here to your next priced fuel stop")
    }

    @Test func wordsAreDesignsCharacterForCharacter() {
        #expect(CostsWords.findingRegionalPrice.unicodeScalars.last?.value == 0x2026)
        // One spelling: the core's Gas price line says the same while a regional price loads.
        #expect(CostsText.sourceText(.pending, now: CostsPreviewData.montanaNow) == CostsWords.findingRegionalPrice)
        #expect(CostsWords.timeZonesNote == "Times are shown in each stop's own time zone.")
        #expect(CostsWords.epaCredit == "Courtesy of FuelEconomy.gov, U.S. Dept. of Energy.")
        #expect(CostsWords.fuelGrade == "Fuel grade" && CostsWords.done == "Done" && CostsWords.cancel == "Cancel")
        #expect(CostsWords.noneEntered("miles per gallon") == "none entered, miles per gallon")
        #expect(CostsWords.summary == "Summary")
        #expect([CostsWords.morningOf, CostsWords.eveningBefore] == ["Morning Of", "Evening Before"] as [String])
    }
}
