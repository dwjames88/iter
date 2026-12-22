import Foundation
import Testing
import IterCosts
import IterModel
@testable import IterFeatures

/// DESIGN 9 and R12-8: a gas price is spoken one way, "3 dollars 9.8 cents per gallon" ("16 cents per kilowatt hour" for an electric
/// vehicle). Every sentence the trip's cost model hands VoiceOver is gathered, in each state that speaks a price, and searched for the
/// superseded forms: "3.098 dollars a gallon" and "at 3 dollars 9.8 cents a gallon" (" a gallon", " a kilowatt hour") and the
/// spelled decimal "9 point 8" ("point" as a word: Sandpoint, a stop's name, is not one).
@MainActor
@Suite struct CostsSpokenPriceTests {
    let montana = CostsPreviewData.montana()
    var tripID: UUID { montana.trip.id }
    var libby: UUID { montana.stopIDs[2] }

    /// Every string under a property whose name has "spoken" in it, at any depth: `spoken`, `spokenLabel`, `spokenValue`,
    /// `distanceSpoken`, `lodgingTotalSpoken`, inside arrays and optionals.
    static func spokenStrings(_ value: Any, inSpoken: Bool = false) -> [String] {
        if inSpoken, let text = value as? String { return [text] }
        return Mirror(reflecting: value).children.flatMap { child in
            spokenStrings(child.value, inSpoken: inSpoken || child.label?.lowercased().contains("spoken") == true)
        }
    }

    /// The bar, the days, the drive rows, Summary and Go's Fuel module for every drive.
    func sentences(_ seed: CostsSeed, regional: RegionalPrices? = nil, typed: String? = nil) -> [String] {
        let model = CostsModelFixture.model(montana, store: CostsModelFixture.store(montana, seed: seed), regional: regional)
        if let typed { #expect(model.setYourPrice(typed) == .saved) }
        let modules = model.driveFuel.indices.map { model.fuel(forDriveAt: $0, priceHere: nil) }
        let values: [Any] = [model.bar as Any, model.days, model.driveFuel, model.summary as Any, modules]
        return values.flatMap { Self.spokenStrings($0) }
    }

    /// Trip Settings', a Fuel stop's and a stay's values too, with a typed trip price and Libby's own.
    func settingsSentences() throws -> [String] {
        let h = try CostsSettingsHarness { seed, montana in
            seed.stops[montana.stopIDs[2]]?.fuelPrice = TypedPrice(milli: 3199, setAt: montana.typedAt, grade: .regular)
            seed.trips[montana.trip.id] = TripCostFields(gasPrice: TypedPrice(milli: 3098, setAt: montana.typedAt, grade: .regular))
        }
        let values: [Any] = [try h.settings().values, try h.road(h.libby).values as Any, try h.stay(h.lodge).values as Any]
        return values.flatMap { Self.spokenStrings($0) }
    }

    @Test func aPriceIsSpokenOneWayInEverySentence() throws {
        var libbyPriced = montana.seed
        libbyPriced.stops[libby]?.fuelPrice = TypedPrice(milli: 3199, setAt: montana.typedAt, grade: .regular)
        var premium = libbyPriced
        premium.trips[tripID] = TripCostFields(fuelGrade: .premium)
        let premiumWeek = RegionalAverage(area: .padd4, grade: .premium, priceMilli: 3598, week: montana.seededAverage.week,
                                          published: montana.seededAverage.published)
        let ev = Vehicle(name: "Test EV", kind: .electric, fuelGrade: .electricity, kWhPer100Miles: 25.0)
        let electric = CostsSeed(trips: [tripID: TripCostFields(electricityPriceMilli: 160)], stops: montana.seed.stops,
                                 vehicles: CostsModelFixture.garage(ev, at: montana.typedAt))
        let all = sentences(montana.seed) + sentences(montana.seed, typed: "3.098") + sentences(libbyPriced)
            + sentences(premium, regional: .seeded([premiumWeek])) + sentences(electric) + (try settingsSentences())

        // Not vacuous: the gathering reaches each kind of sentence that carries a price.
        #expect(all.contains("Fuel 5.5 gallons, 17 dollars 4 cents, at 3 dollars 9.8 cents per gallon"), "a drive row")
        #expect(all.contains("3 dollars 9.8 cents per gallon"), "the Your price field with a price")
        #expect(all.contains { $0.hasPrefix("Leg 1, ") && $0.hasSuffix("5.5 gallons at 3 dollars 9.8 cents per gallon") }, "By Leg")
        #expect(all.contains("Libby, entered Jun 11, 3 dollars 19.9 cents per gallon, legs 4 to 5"), "a source row")
        #expect(all.contains { $0.hasSuffix("3 dollars 19.9 cents per gallon was for Regular") }, "a passed-over price")
        #expect(all.contains { $0.hasSuffix("at 3 dollars 9.8 cents per gallon, EIA Rocky Mountain average, week of Jun 7") }, "Go's Fuel")
        #expect(all.contains("16 cents per kilowatt hour"), "an electricity price")
        #expect(all.contains("3 dollars 19.9 cents per gallon"), "Libby's Price here, from its stop's model")
        #expect(all.contains("Fuel, 48 dollars 64 cents, 15.7 gallons"), "a pair names no price (9)")

        let superseded = all.filter { sentence in
            sentence.contains(" a gallon") || sentence.contains(" a kilowatt hour")
                || sentence.split { !$0.isLetter }.contains { $0.lowercased() == "point" }
        }
        #expect(superseded.isEmpty, "\(superseded)")
    }
}
