import Foundation
import Testing
import IterCosts
import IterModel
@testable import IterFeatures

/// A stop's road section, 2a (DESIGN 2.4) on the Montana sample: Kind with its dwell rule, Skip this stop, Price here on
/// the Fuel stop (Libby) and none at Charge, the refill line, and the three distances. Every edit is written at once, as one named undo
/// step.
@MainActor
@Suite struct CostsStopRoadTests {
    @Test func roleChangeSetsDwell() throws {
        let h = try CostsSettingsHarness()
        let logan = try h.road(h.logan)
        let record = try #require(h.stopRecord(h.logan))
        h.act { h.library.trips.setDwell(record, minutes: 60) }
        #expect(logan.values?.role == .sight)
        logan.setRole(.food)
        #expect(logan.values?.role == .food && h.stop(h.logan)?.dwellMinutes == 45 && h.stop(h.logan)?.kind == .waypoint)
        #expect(h.undo.undoActionName == "Change Stop Type")
        // One step: the role and the dwell together.
        h.undo.undo()
        #expect(logan.values?.role == .sight && h.stop(h.logan)?.dwellMinutes == 60)
        // A dwell he chose stays.
        h.act { h.library.trips.setDwell(record, minutes: 90) }
        logan.setRole(.food)
        #expect(h.stop(h.logan)?.dwellMinutes == 90)
        logan.setRole(.photo)
        #expect(h.stop(h.logan)?.kind == .light && h.stop(h.logan)?.dwellMinutes == 90)
        // A Photo stop's default is its window (a dwell of 0): leaving it, the new role's default.
        h.act { h.library.trips.setDwell(record, minutes: 0) }
        logan.setRole(.sight)
        #expect(h.stop(h.logan)?.kind == .waypoint && h.stop(h.logan)?.dwellMinutes == 60)
        #expect(h.store.stopCosts(h.logan).role == .sight)
    }

    @Test func waypointLocksDwell() throws {
        let h = try CostsSettingsHarness()
        let logan = try h.road(h.logan)
        #expect(h.stop(h.logan)?.dwellMinutes == 120)
        logan.setRole(.waypoint)
        #expect(h.stop(h.logan)?.dwellMinutes == 0 && logan.values?.role.isDwellLocked == true)
        logan.setRole(.rest)
        #expect(h.stop(h.logan)?.dwellMinutes == 15 && logan.values?.role.isDwellLocked == false)
        #expect(logan.values?.roles == StopRole.allCases && logan.values?.roles.contains(.charge) == true)
    }

    @Test func skipToggles() throws {
        let h = try CostsSettingsHarness()
        let sandpoint = try h.road(h.sandpoint)
        #expect(sandpoint.values?.isSkipped == false)
        sandpoint.setSkipped(true)
        #expect(sandpoint.values?.isSkipped == true && h.store.stopCosts(h.sandpoint).isSkipped)
        #expect(h.undo.undoActionName == "Skip Stop")
        let revision = h.store.revision
        sandpoint.setSkipped(true)
        #expect(h.store.revision == revision)
        h.undo.undo()
        #expect(sandpoint.values?.isSkipped == false && !h.undo.canUndo)
        #expect(h.stop(h.sandpoint) != nil)
    }

    @Test func priceHereLibby() throws {
        let h = try CostsSettingsHarness()
        let libby = try h.road(h.libby)
        let empty = try #require(libby.values?.priceHere)
        #expect(empty.label == "Regular" && empty.text == nil && empty.prompt == "Add" && empty.unit == "per gallon")
        #expect(empty.caption == "Prices every leg from here to your next priced fuel stop" && !empty.showsUseAverages)
        #expect(empty.spokenLabel == "Gas price" && empty.spokenValue == "none entered, per gallon")
        #expect(libby.setPriceHere("3.199") == .saved)
        #expect(h.store.stopCosts(h.libby).fuelPrice == TypedPrice(milli: 3199, setAt: h.montana.typedAt, grade: .regular))
        #expect(h.undo.undoActionName == "Change Price Here")
        let typed = try #require(libby.values?.priceHere)
        #expect(typed.text == "$3.199" && typed.caption == "Entered Jun 11 · used on 2 legs" && typed.gradeNote == nil)
        #expect(typed.spokenValue == "3 dollars 19.9 cents per gallon")
        #expect(h.costs.bar?.fuel.value == "$49.21")
        libby.clearPriceHere()
        #expect(h.undo.undoActionName == "Change Price Here")
        #expect(libby.values?.priceHere?.caption == "Prices every leg from here to your next priced fuel stop")
        #expect(h.costs.bar?.fuel.value == "$48.64")
        h.undo.undo()
        #expect(h.store.stopCosts(h.libby).fuelPrice?.milli == 3199)
        #expect(try h.road(h.sandpoint).values?.priceHere == nil)
    }

    @Test func priceHereGradeNote() throws {
        let h = try CostsSettingsHarness()
        let libby = try h.road(h.libby)
        #expect(libby.setPriceHere("3.199") == .saved)
        let truck = Vehicle(name: "2022 Ford F-250", kind: .diesel, fuelGrade: .diesel, combinedMPG: 18)
        h.act { h.store.saveVehicle(truck, makeDefault: true, actionName: CostsWords.addVehicle, undoManager: h.undo) }
        h.costs.refresh()
        let field = try #require(libby.values?.priceHere)
        #expect(field.label == "Diesel" && field.gradeNote == "$3.199 was for Regular")
        #expect(field.caption == "Entered Jun 11 · used on 0 legs")
    }

    @Test func priceHereEntryFormsAndRangeEdges() throws {
        let h = try CostsSettingsHarness()
        let libby = try h.road(h.libby)
        for refused in ["abc", "21", "0.499", "20.001", "0,5", "3.1999"] {
            #expect(libby.setPriceHere(refused) == .invalid("Enter a price from $0.500 to $20.000"), "\(refused)")
        }
        #expect(h.store.revision == 0 && !h.undo.canUndo)
        #expect(libby.setPriceHere("$0.500") == .saved)
        #expect(h.store.stopCosts(h.libby).fuelPrice?.milli == 500)
        #expect(libby.setPriceHere("20.000") == .saved)
        #expect(h.store.stopCosts(h.libby).fuelPrice?.milli == 20_000)
        let german = try CostsSettingsHarness(locale: Locale(identifier: "de_DE"))
        #expect(try german.road(german.libby).setPriceHere("3,199") == .saved)
        #expect(german.store.stopCosts(german.libby).fuelPrice?.milli == 3199)
    }

    @Test func anEmptiedPriceHereClearsItAsClearDoes() throws {
        let h = try CostsSettingsHarness()
        let libby = try h.road(h.libby)
        // Nothing typed yet: emptying it changes nothing and leaves no step.
        #expect(libby.setPriceHere("") == .saved)
        #expect(h.store.revision == 0 && !h.undo.canUndo)
        #expect(libby.setPriceHere("3.199") == .saved)
        #expect(h.costs.bar?.fuel.value == "$49.21")
        #expect(libby.setPriceHere("  ") == .saved)
        #expect(h.store.stopCosts(h.libby).fuelPrice == nil && h.undo.undoActionName == "Change Price Here")
        #expect(libby.values?.priceHere?.text == nil && h.costs.bar?.fuel.value == "$48.64")
        h.undo.undo()
        #expect(h.store.stopCosts(h.libby).fuelPrice?.milli == 3199)
    }

    @Test func threeDistancesSandpoint() throws {
        let h = try CostsSettingsHarness()
        #expect(try h.road(h.sandpoint).values?.threeDistances == "105.3 mi from Libby · 194.9 mi today · 428.3 mi from Great Falls")
    }

    /// Fuel and Charge against the trip's vehicle (`RefillKind.of`): Price here only at a Fuel stop of a trip whose vehicle takes
    /// fuel, never at Charge; with no vehicle Choose Vehicle at either, and no line; a role that does not refill the vehicle says so.
    @Test func fuelAndChargeAgainstTheTripsVehicle() throws {
        let leaf = Vehicle(name: "2024 Nissan Leaf", kind: .electric, fuelGrade: .electricity, kWhPer100Miles: 30)
        let note = "Does not count as a refill for this trip's vehicle"
        func libby(_ role: StopRole, _ vehicles: [Vehicle]?) throws -> StopRoadValues {
            let h = try CostsSettingsHarness { seed, montana in
                seed.stops[montana.stopIDs[2]]?.role = role
                if let vehicles {
                    seed.vehicles = vehicles.map { GarageVehicle(vehicle: $0, isDefault: true, createdAt: .distantPast, updatedAt: .distantPast) }
                }
            }
            return try #require(try h.road(h.libby).values)
        }
        // The Camry (gas): the field at Fuel; at Charge no field and the line.
        let gasFuel = try libby(.fuel, nil), gasCharge = try libby(.charge, nil)
        #expect(gasFuel.priceHere != nil && !gasFuel.showsChooseVehicle && gasFuel.refillNote == nil)
        #expect(gasCharge.role == .charge && gasCharge.priceHere == nil && !gasCharge.showsChooseVehicle && gasCharge.refillNote == note)
        // An electric vehicle: no field anywhere; the line at Fuel, none at Charge.
        let evFuel = try libby(.fuel, [leaf]), evCharge = try libby(.charge, [leaf])
        #expect(evFuel.priceHere == nil && !evFuel.showsChooseVehicle && evFuel.refillNote == note)
        #expect(evCharge.priceHere == nil && !evCharge.showsChooseVehicle && evCharge.refillNote == nil)
        // No vehicle: Choose Vehicle at both, no field and no line (never `RefillKind.of(nil)` here).
        let noneFuel = try libby(.fuel, []), noneCharge = try libby(.charge, [])
        #expect(noneFuel.priceHere == nil && noneFuel.showsChooseVehicle && noneFuel.refillNote == nil)
        #expect(noneCharge.priceHere == nil && noneCharge.showsChooseVehicle && noneCharge.refillNote == nil)
        // Any other role: none of the three.
        let rest = try libby(.rest, [])
        #expect(rest.priceHere == nil && !rest.showsChooseVehicle && rest.refillNote == nil)
    }

    /// The Kind menu is every role, Charge after Fuel; Charge's default dwell is 30 minutes, not locked, under `ev.charger`.
    @Test func theKindMenuOffersChargeWithItsThirtyMinutes() throws {
        let h = try CostsSettingsHarness()
        let libby = try h.road(h.libby)
        #expect(libby.values?.roles == [.photo, .sight, .food, .fuel, .charge, .rest, .waypoint, .lodging])
        #expect(StopRole.charge.symbol == "ev.charger" && StopRole.charge.title == "Charge")
        #expect(h.stop(h.libby)?.dwellMinutes == 15)
        libby.setRole(.charge)
        #expect(libby.values?.role == .charge && libby.values?.role.isDwellLocked == false)
        #expect(h.stop(h.libby)?.dwellMinutes == 30 && h.stop(h.libby)?.kind == .waypoint && h.store.stopCosts(h.libby).role == .charge)
    }

    /// A stop that becomes Charge holds no typed price, from Fuel directly or by way of another role, cleared in the role change's own
    /// step, so one Undo brings back the role, the dwell and the price together. Fuel -> Rest -> Fuel keeps it.
    @Test func becomingChargeClearsATypedPriceInTheRoleChangesStep() throws {
        let h = try CostsSettingsHarness()
        let libby = try h.road(h.libby)
        #expect(libby.setPriceHere("3.199") == .saved)
        libby.setRole(.charge)
        #expect(h.store.stopCosts(h.libby).role == .charge && h.store.stopCosts(h.libby).fuelPrice == nil)
        #expect(h.undo.undoActionName == "Change Stop Type")
        h.undo.undo()
        #expect(h.store.stopCosts(h.libby).role == .fuel && h.store.stopCosts(h.libby).fuelPrice?.milli == 3199)
        #expect(h.stop(h.libby)?.dwellMinutes == 15 && libby.values?.priceHere?.text == "$3.199")
        // Redo makes it Charge again with no price and its 30 minutes; Undo once more brings both back.
        h.undo.redo()
        #expect(h.store.stopCosts(h.libby).role == .charge && h.store.stopCosts(h.libby).fuelPrice == nil && h.stop(h.libby)?.dwellMinutes == 30)
        h.undo.undo()
        #expect(h.store.stopCosts(h.libby).role == .fuel && h.store.stopCosts(h.libby).fuelPrice?.milli == 3199)
        // By way of Rest: the price stays at Rest, and goes at Charge.
        libby.setRole(.rest)
        #expect(h.store.stopCosts(h.libby).fuelPrice?.milli == 3199 && libby.values?.priceHere == nil)
        libby.setRole(.charge)
        #expect(h.store.stopCosts(h.libby).role == .charge && h.store.stopCosts(h.libby).fuelPrice == nil)
        h.undo.undo()
        #expect(h.store.stopCosts(h.libby).role == .rest && h.store.stopCosts(h.libby).fuelPrice?.milli == 3199)
        // Back to Fuel: the price it kept is shown again.
        libby.setRole(.fuel)
        #expect(h.store.stopCosts(h.libby).fuelPrice?.milli == 3199 && libby.values?.priceHere?.text == "$3.199")
    }

    /// A typed price prices legs ONLY while its stop's role is Fuel. Kept under another role it is neither shown nor read, and the legs
    /// after it are priced as if nothing were typed there; back to Fuel, they are priced from it again, its entered date unchanged. End to
    /// end: the road section's `setRole` on the store the trip's cost model reads, through the stop-price filter in
    /// `TripCostsModel.recompute`. Each write refreshes that model before it returns, so every figure is read at once.
    @Test func aTypedPricePricesLegsOnlyWhileItsStopIsFuel() throws {
        let h = try CostsSettingsHarness()
        // Typed on Fri, Jun 11; every role change is made two days later, so a change that stamped the price again would read "Jun 13".
        #expect(try h.road(h.libby).setPriceHere("3.199") == .saved)
        let typed = try #require(h.store.stopCosts(h.libby).fuelPrice)
        let twoDaysLater = typed.setAt.addingTimeInterval(2 * 86_400)
        let later = StopRoadModel(tripID: h.tripID, stopID: h.libby, library: h.library, store: h.store, costs: h.costs,
                                  now: { twoDaysLater }, timeZone: h.denver, locale: h.locale, undoManager: h.undo)
        let libby = try #require(later)
        let fromLibby = LegPrice.Source.fuelStop(stopID: h.libby, name: "Libby", setAt: typed.setAt)
        // The drives priced from Libby's price, by index (0 to 4: Great Falls → Logan Pass … Sandpoint → Spokane).
        func pricedFromLibby() -> [Int] { h.costs.prices.indices.filter { h.costs.prices[$0].source == fromLibby } }
        // Fuel with its price: the two drives after Libby, and Fuel $49.21.
        #expect(h.costs.bar?.fuel.value == "$49.21")
        #expect(pricedFromLibby() == [3, 4] && h.costs.prices[3].priceMilli == 3199 && h.costs.prices[4].priceMilli == 3199)
        #expect(libby.values?.priceHere?.caption == "Entered Jun 11 · used on 2 legs")
        // Photo and Lodging change the stop's kind too. This test's basis is fixed, so the filter sees them through `StopRole.of`'s
        // fallback to the kind it holds, not the kind a rescheduled trip would carry; either way no price is read.
        for role in [StopRole.rest, .food, .sight, .waypoint, .photo, .lodging] {
            // Another role: the price is kept in the store, not shown, and not read: every leg takes the regional $3.098, Fuel $48.64.
            libby.setRole(role)
            #expect(h.costs.bar?.fuel.value == "$48.64", "\(role)")
            #expect(pricedFromLibby().isEmpty && h.costs.prices.allSatisfy { $0.priceMilli == 3098 }, "\(role)")
            #expect(libby.values?.priceHere == nil && h.store.stopCosts(h.libby).fuelPrice == typed, "\(role)")
            // Fuel again: priced from it again, with the same entered date.
            libby.setRole(.fuel)
            #expect(h.costs.bar?.fuel.value == "$49.21", "\(role)")
            #expect(pricedFromLibby() == [3, 4] && h.store.stopCosts(h.libby).fuelPrice?.setAt == typed.setAt, "\(role)")
            #expect(libby.values?.priceHere?.caption == "Entered Jun 11 · used on 2 legs", "\(role)")
        }
        // Charge: the price goes with the change, and nothing is priced from Libby.
        libby.setRole(.charge)
        #expect(h.costs.bar?.fuel.value == "$48.64" && pricedFromLibby().isEmpty && h.store.stopCosts(h.libby).fuelPrice == nil)
    }

    /// Where the field is not shown nothing is written or cleared, whatever the text, with no step and no message: at a Charge stop, at a
    /// Fuel stop of an electric trip or of a trip with no vehicle, and at a stop that keeps a price under another role, where emptying
    /// the field or its Clear must not clear the kept price.
    @Test func whereTheFieldIsHiddenNothingIsWrittenOrCleared() throws {
        let leaf = Vehicle(name: "2024 Nissan Leaf", kind: .electric, fuelGrade: .electricity, kWhPer100Miles: 30)
        let charge = try CostsSettingsHarness { seed, montana in seed.stops[montana.stopIDs[2]]?.role = .charge }
        let electric = try CostsSettingsHarness { seed, _ in
            seed.vehicles = [GarageVehicle(vehicle: leaf, isDefault: true, createdAt: .distantPast, updatedAt: .distantPast)]
        }
        let none = try CostsSettingsHarness { seed, _ in seed.vehicles = [] }
        for (h, name) in [(charge, "Charge"), (electric, "electric"), (none, "no vehicle")] {
            let libby = try h.road(h.libby)
            #expect(libby.setPriceHere("3.199") == .saved && libby.setPriceHere("35") == .saved, "\(name)")
            #expect(h.store.stopCosts(h.libby).fuelPrice == nil && h.store.revision == 0 && !h.undo.canUndo, "\(name)")
        }
        // A price kept under Rest: emptying the field, or its Clear, leaves it.
        let h = try CostsSettingsHarness()
        let libby = try h.road(h.libby)
        #expect(libby.setPriceHere("3.199") == .saved)
        libby.setRole(.rest)
        let revision = h.store.revision
        #expect(libby.setPriceHere("") == .saved && libby.setPriceHere("3.299") == .saved)
        libby.clearPriceHere()
        #expect(h.store.stopCosts(h.libby).fuelPrice?.milli == 3199 && h.store.revision == revision)
        #expect(h.undo.undoActionName == "Change Stop Type")
    }

    @Test func aKindChangedElsewhereWinsOverTheStoredRole() throws {
        // Libby is stored as Fuel; the trip builder makes it Lodging. The scheduler sleeps there, so 2a says Lodging with no Price here.
        let h = try CostsSettingsHarness()
        let libby = try h.road(h.libby)
        #expect(libby.values?.role == .fuel)
        let record = try #require(h.stopRecord(h.libby))
        h.act { h.library.trips.setKind(record, to: .lodging) }
        let values = try #require(libby.values)
        #expect(values.role == .lodging && values.priceHere == nil && !values.showsChooseVehicle)
        #expect(h.store.stopCosts(h.libby).role == .fuel)
        // Choosing Lodging, the role it already shows, writes nothing.
        let revision = h.store.revision
        libby.setRole(.lodging)
        #expect(h.store.revision == revision)
    }

    @Test func aStopThatIsGoneHasNoSection() throws {
        let h = try CostsSettingsHarness()
        #expect(StopRoadModel(tripID: h.tripID, stopID: UUID(), library: h.library, store: h.store, costs: h.costs, now: h.clock,
                              timeZone: h.denver, locale: h.locale) == nil)
        let spokane = try h.road(h.spokane)
        let record = try #require(h.stopRecord(h.spokane))
        h.act { h.library.trips.removeStop(record) }
        #expect(spokane.values == nil)
    }
}
