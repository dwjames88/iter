import Foundation
import Testing
import IterCosts
import IterModel
import IterStore
@testable import IterFeatures

/// Trip Settings (DESIGN 2.13, 2.8) on the Montana sample: a draft that Cancel drops and Done writes at once to the library and the
/// costs store as one undo step, and every row with its value and its rule.
@MainActor
@Suite struct CostsTripSettingsTests {
    @Test func cancelChangesNothing() throws {
        let h = try CostsSettingsHarness()
        let settings = try h.settings()
        let before = settings.values
        settings.setName("Glacier Loop")
        settings.setDayCount(3)
        settings.setDayStart(LocalTime(hour: 6, minute: 0))
        settings.setDrivingLimit(.noLimit)
        #expect(settings.setYourPrice("3.199") == .saved)
        #expect(settings.setNightlyBudget("200") == .saved)
        #expect(settings.values.name == "Glacier Loop")
        // Nothing is written while the sheet is open.
        #expect(h.store.revision == 0)
        #expect(h.library.trips.value(id: h.tripID)?.name == "Montana Loop")
        settings.cancel()
        #expect(settings.values == before)
        settings.done()
        #expect(h.store.revision == 0 && !h.undo.canUndo)
        #expect(h.store.tripCosts(h.tripID) == .empty)
        #expect(h.store.lastPrices == LastPrices())
    }

    @Test func doneAppliesAtOnceAsOneUndoStep() throws {
        let h = try CostsSettingsHarness()
        #expect(h.costs.bar?.fuel.value == "$48.64")
        let settings = try h.settings()
        settings.setName(" Montana High Line ")
        #expect(settings.setYourPrice("3.199") == .saved)
        settings.done()
        #expect(h.library.trips.value(id: h.tripID)?.name == "Montana High Line")
        #expect(h.store.tripCosts(h.tripID).gasPrice == TypedPrice(milli: 3199, setAt: h.montana.typedAt, grade: .regular))
        #expect(h.costs.bar?.fuel.value == "$50.23")
        #expect(h.store.lastPrices.gasMilli == 3199)
        #expect(h.undo.undoActionName == "Trip Settings")
        h.undo.undo()
        // Undo is not the sheet's: the open cost model observes the store in the app.
        h.costs.refresh()
        // One step restores both stores.
        #expect(h.library.trips.value(id: h.tripID)?.name == "Montana Loop")
        #expect(h.store.tripCosts(h.tripID).gasPrice == nil)
        #expect(h.costs.bar?.fuel.value == "$48.64")
        #expect(!h.undo.canUndo)
        // Remembering the price is not an edit, so Undo leaves it.
        #expect(h.store.lastPrices.gasMilli == 3199)
    }

    @Test func shortenDaysWarns() throws {
        let h = try CostsSettingsHarness()
        let settings = try h.settings()
        #expect(settings.values.stopsMovedWarning == nil)
        settings.setDayCount(1)
        #expect(settings.values.stopsMovedWarning == "3 stops will move to Day 1, the new last day. You can undo this.")
        settings.setDayCount(0)
        settings.setDayCount(61)
        #expect(settings.values.dayCount == 1)
        settings.done()
        let trip = try #require(h.library.trips.value(id: h.tripID))
        #expect(trip.dayCount == 1 && trip.stops.allSatisfy { $0.dayIndex == 0 })
        // A change to the library alone is still the sheet's one step, and writes no cost field.
        #expect(h.undo.undoActionName == "Trip Settings")
        #expect(h.store.revision == 0)
        h.undo.undo()
        #expect(h.library.trips.value(id: h.tripID)?.dayCount == 2)
        #expect(h.stop(h.libby)?.dayIndex == 1)
    }

    @Test func nameRequired() throws {
        let h = try CostsSettingsHarness()
        let settings = try h.settings()
        settings.setName("   ")
        #expect(!settings.values.canFinish)
        settings.done()
        #expect(h.library.trips.value(id: h.tripID)?.name == "Montana Loop" && !h.undo.canUndo)
        settings.setName(String(repeating: "a", count: 121))
        #expect(!settings.values.canFinish)
        settings.setName(String(repeating: "a", count: 120))
        #expect(settings.values.canFinish)
    }

    @Test func drivingLimitNoLimitStoresZeroAndRoundTrips() throws {
        let h = try CostsSettingsHarness()
        // nil reads as 8 h, and a sheet that changes nothing leaves it nil.
        let first = try h.settings()
        #expect(first.values.drivingLimit == .minutes(480))
        first.setDrivingLimit(.minutes(480))
        first.done()
        #expect(h.store.tripCosts(h.tripID).drivingLimitMinutes == nil && h.store.revision == 0)
        // No limit is stored as 0 and reads back as No limit.
        let second = try h.settings()
        second.setDrivingLimit(.noLimit)
        second.done()
        #expect(h.store.tripCosts(h.tripID).drivingLimitMinutes == 0)
        #expect(try h.settings().values.drivingLimit == .noLimit)
        // n is stored as n; a figure off 2.13's half hours from 1 h to 16 h is refused, not rounded.
        let third = try h.settings()
        third.setDrivingLimit(.minutes(300))
        third.setDrivingLimit(.minutes(45))
        third.setDrivingLimit(.minutes(990))
        #expect(third.values.drivingLimit == .minutes(300))
        third.done()
        #expect(h.store.tripCosts(h.tripID).drivingLimitMinutes == 300)
        #expect(try h.settings().values.drivingLimit == .minutes(300))
        let steps = TripSettingsModel.drivingLimits
        #expect(steps.count == 32 && steps.first == .minutes(60) && steps[30] == .minutes(960) && steps.last == .noLimit)
    }

    @Test func drivingLimitStepsAreValuesAndNewAreaOptionsAreWords() {
        // The view writes each duration as the Day pane does; the model gives the values and the one word.
        let steps = TripSettingsModel.drivingLimits
        #expect(steps[14] == .minutes(480) && steps[15] == .minutes(510) && steps.last == .noLimit)
        #expect(CostsWords.noLimit == "No limit")
        #expect(TransferTiming.allCases.map(CostsWords.transferTiming) == ["Morning Of", "Evening Before"])
    }

    @Test func theDayStartAlreadyShownChangesNothing() throws {
        let h = try CostsSettingsHarness()
        let settings = try h.settings()
        settings.setDayStart(LocalTime(hour: 8, minute: 0))
        settings.done()
        #expect(h.store.tripCosts(h.tripID).dayStartMinutes == nil && h.store.revision == 0 && !h.undo.canUndo)
    }

    @Test func theSheetShowsTheDaySettingsTheSchedulerWillBeGiven() throws {
        let stored = TripCostFields(dayStartMinutes: 390, dayStartOverrides: [1: 315, 4: 300], drivingLimitMinutes: 0, latestArrivalMinutes: 1_320)
        let h = try CostsSettingsHarness { seed, montana in seed.trips[montana.trip.id] = stored }
        let values = try h.settings().values
        let days = stored.daySettings(dayCount: 2)
        #expect(values.dayStart == days.start && values.overrides == days.startOverrides && values.latestArrival == days.latestArrival)
        #expect(values.latestArrivalOn && values.drivingLimit == .noLimit && days.drivingLimitMinutes == nil)
        #expect(values.overrides == [1: LocalTime(hour: 5, minute: 15)])
    }

    @Test func economyRowOffersTheVehiclesFiguresAndIsEmptyForElectric() throws {
        let h = try CostsSettingsHarness()
        let settings = try h.settings()
        #expect(settings.values.economy == [EconomyOption(basis: .combined, title: "Combined", value: "32", isSelected: true),
                                            EconomyOption(basis: .highway, title: "Highway", value: "39", isSelected: false),
                                            EconomyOption(basis: .custom, title: "Custom", value: nil, isSelected: false)])
        settings.setBasis(.highway)
        #expect(settings.values.economy.map { $0.isSelected } == [false, true, false])
        let leaf = Vehicle(name: "2024 Nissan Leaf", kind: .electric, fuelGrade: .electricity, kWhPer100Miles: 30)
        h.act { h.store.saveVehicle(leaf, makeDefault: false, actionName: CostsWords.addVehicle, undoManager: h.undo) }
        settings.setVehicle(leaf.id)
        #expect(settings.values.economy.isEmpty)
        let none = try CostsSettingsHarness { seed, _ in seed.vehicles = [] }
        #expect(try none.settings().values.economy.isEmpty)
    }

    @Test func doneKeepsWhatAnotherWindowChangedWhileTheSheetWasOpen() throws {
        let h = try CostsSettingsHarness()
        let settings = try h.settings()
        // Window B, while the sheet is open: a typed Your price and a rename.
        let typed = TypedPrice(milli: 3199, setAt: h.montana.typedAt, grade: .regular)
        h.act {
            h.store.setTripCosts(TripCostFields(gasPrice: typed), for: h.tripID, actionName: CostsWords.changeGasPrice, undoManager: h.undo)
        }
        let record = try #require(h.library.trips.trip(id: h.tripID))
        h.act { h.library.trips.rename(record, to: "Glacier Run") }
        // The sheet changes only the day start.
        settings.setDayStart(LocalTime(hour: 6, minute: 0))
        settings.done()
        let fields = h.store.tripCosts(h.tripID)
        #expect(fields.gasPrice == typed && fields.dayStartMinutes == 360)
        #expect(h.library.trips.value(id: h.tripID)?.name == "Glacier Run")
        #expect(h.undo.undoActionName == "Trip Settings")
        // One undo takes back the sheet's change only.
        h.undo.undo()
        #expect(h.store.tripCosts(h.tripID).gasPrice == typed && h.store.tripCosts(h.tripID).dayStartMinutes == nil)
        #expect(h.library.trips.value(id: h.tripID)?.name == "Glacier Run")
    }

    @Test func latestArrivalCapsAt2359() throws {
        let h = try CostsSettingsHarness { seed, montana in seed.trips[montana.trip.id] = TripCostFields(latestArrivalMinutes: 1_500) }
        let settings = try h.settings()
        // 1:00 AM the next day, from another holder, is not a time of day: unknown, so off, never clamped to 11:59 PM.
        #expect(!settings.values.latestArrivalOn && settings.values.latestArrival == LocalTime(hour: 22, minute: 0))
        settings.done()
        #expect(h.store.tripCosts(h.tripID).latestArrivalMinutes == 1_500)
        settings.setLatestArrivalOn(true)
        #expect(settings.values.latestArrivalOn && settings.values.latestArrival == LocalTime(hour: 22, minute: 0))
        settings.setLatestArrival(LocalTime(hour: 23, minute: 59))
        settings.done()
        #expect(h.store.tripCosts(h.tripID).latestArrivalMinutes == 1_439)
        let reopened = try h.settings()
        #expect(reopened.values.latestArrivalOn && reopened.values.latestArrival == LocalTime(hour: 23, minute: 59))
        reopened.setLatestArrivalOn(false)
        reopened.done()
        #expect(h.store.tripCosts(h.tripID).latestArrivalMinutes == nil)
    }

    @Test func dayStartAndItsOverrides() throws {
        let h = try CostsSettingsHarness()
        let settings = try h.settings()
        #expect(settings.values.dayStart == LocalTime(hour: 8, minute: 0) && settings.values.overrides.isEmpty)
        settings.setDayStart(LocalTime(hour: 6, minute: 30))
        settings.setDayStart(onDay: 0, to: LocalTime(hour: 7, minute: 0))
        settings.setDayStart(onDay: 0, to: nil)
        settings.setDayStart(onDay: 1, to: LocalTime(hour: 5, minute: 15))
        settings.setDayStart(onDay: 2, to: LocalTime(hour: 4, minute: 0))
        #expect(settings.values.overrides == [1: LocalTime(hour: 5, minute: 15)])
        settings.done()
        #expect(h.store.tripCosts(h.tripID).dayStartMinutes == 390)
        #expect(h.store.tripCosts(h.tripID).dayStartOverrides == [1: 315])
        // A shorter trip drops the days it no longer has.
        let reopened = try h.settings()
        #expect(reopened.values.dayStart == LocalTime(hour: 6, minute: 30))
        reopened.setDayCount(1)
        #expect(reopened.values.overrides.isEmpty)
        reopened.done()
        #expect(h.store.tripCosts(h.tripID).dayStartOverrides.isEmpty)
        #expect(h.undo.undoActionName == "Trip Settings")
    }

    @Test func transferDefaultIsStoredButMovesNothingYet() throws {
        let h = try CostsSettingsHarness()
        let settings = try h.settings()
        #expect(settings.values.transferTimingDefault == .morning)
        settings.setTransferTimingDefault(.eveningBefore)
        settings.done()
        #expect(h.store.tripCosts(h.tripID).transferTimingDefault == .eveningBefore)
        #expect(try h.settings().values.transferTimingDefault == .eveningBefore)
        // Nothing the scheduler reads moved: the trip's own transfers are as they were.
        let trip = try #require(h.library.trips.value(id: h.tripID))
        #expect(trip.transferTimings.isEmpty && trip.transferTiming(intoDay: 1) == .morning)
        let reopened = try h.settings()
        reopened.setTransferTimingDefault(.morning)
        reopened.done()
        #expect(h.store.tripCosts(h.tripID).transferTimingDefault == nil)
    }

    @Test func yourPriceSuggestionWhenOff() throws {
        let h = try CostsSettingsHarness(regional: .off)
        let glacierID = h.act { h.library.trips.create(name: "Glacier", startDay: LocalDay(year: 2027, month: 7, day: 1), dayCount: 1).id }
        let glacier = try h.settings(glacierID, costs: h.costsModel(for: glacierID, regional: .off))
        #expect(glacier.setYourPrice("3.098") == .saved)
        glacier.done()
        #expect(h.store.lastPrices.gasMilli == 3098)
        let settings = try h.settings()
        #expect(settings.values.yourPrice.suggestion == "Use $3.098 (last used)")
        settings.useLastPrice()
        let field = settings.values.yourPrice
        #expect(field.text == "$3.098" && field.suggestion == nil && field.showsUseAverages && field.caption == "entered Jun 11")
        settings.clearYourPrice()
        #expect(settings.values.yourPrice.text == nil && !settings.values.yourPrice.showsUseAverages)
        // Where an average prices the legs, nothing is suggested.
        let seeded = try CostsSettingsHarness()
        seeded.store.setLastPrice(milli: 3098, for: .gallons)
        #expect(try seeded.settings().values.yourPrice.suggestion == nil)
    }

    @Test func regionalRowsMontana() throws {
        #expect(try CostsSettingsHarness().settings().values.regionalRows == ["EIA Rocky Mountain average, week of Jun 7"])
        #expect(try CostsSettingsHarness(regional: .off).settings().values.regionalRows == ["Off until their source is enabled"])
    }

    @Test func fuelGradeRowEditsTheTripOnly() throws {
        let h = try CostsSettingsHarness()
        let settings = try h.settings()
        #expect(settings.values.fuelGrade == .regular && settings.values.fuelGrades == [.regular, .midgrade, .premium])
        // Diesel is not a gas car's grade: refused.
        settings.setFuelGrade(.diesel)
        #expect(settings.values.fuelGrade == .regular)
        settings.setFuelGrade(.premium)
        #expect(settings.values.fuelGrade == .premium)
        settings.done()
        #expect(h.store.tripCosts(h.tripID).fuelGrade == .premium)
        #expect(h.store.costingVehicle(forTrip: h.tripID)?.fuelGrade == .premium)
        // Another trip on the Camry, and the Garage, still read Regular.
        #expect(h.store.costingVehicle(forTrip: UUID())?.fuelGrade == .regular)
        let garageGrades = h.store.vehicles.map { $0.vehicle.fuelGrade }
        #expect(garageGrades == [.regular])
        let rows = try h.settings().values.vehicleRows.map { $0.detail }
        #expect(rows == ["32 mpg combined · 28 city · 39 highway · Regular"])
        // The Camry's own grade is stored as nil: the trip follows the vehicle again.
        let reopened = try h.settings()
        reopened.setFuelGrade(.regular)
        reopened.setFuelGrade(.electricity)
        reopened.done()
        #expect(h.store.tripCosts(h.tripID).fuelGrade == nil)
    }

    @Test func tripGradeOverridesTheVehicleAndPassesOverAWrongGradeStopPrice() throws {
        let h = try CostsSettingsHarness()
        let libby = try h.road(h.libby)
        #expect(libby.setPriceHere("3.199") == .saved)
        #expect(h.store.stopCosts(h.libby).fuelPrice?.grade == .regular)
        let settings = try h.settings()
        settings.setFuelGrade(.premium)
        #expect(settings.setYourPrice("3.459") == .saved)
        settings.done()
        #expect(h.store.tripCosts(h.tripID).gasPrice?.grade == .premium)
        let logan = try h.road(h.logan)
        logan.setRole(.fuel)
        #expect(logan.setPriceHere("3.050") == .saved)
        #expect(h.store.stopCosts(h.logan).fuelPrice?.grade == .premium)
        // Logan Pass prices legs 2 and 3. Libby's Regular price is passed over, and legs 4 and 5 take Your price, not Logan Pass's.
        let legPrices = h.costs.prices.map { $0.priceMilli }
        #expect(legPrices == [3459, 3050, 3050, 3459, 3459] as [Int?])
        let libbyField = try #require(libby.values?.priceHere)
        #expect(libbyField.label == "Premium")
        #expect(libbyField.gradeNote == "$3.199 was for Regular")
        #expect(libbyField.caption == "Entered Jun 11 · used on 0 legs")
        let loganField = try #require(logan.values?.priceHere)
        #expect(loganField.caption == "Entered Jun 11 · used on 2 legs" && loganField.gradeNote == nil)
    }

    @Test func yourPriceEntryFormsAndRangeEdges() throws {
        let h = try CostsSettingsHarness()
        let settings = try h.settings()
        #expect(settings.setYourPrice("3.199") == .saved)
        #expect(settings.values.yourPrice.text == "$3.199")
        #expect(settings.setYourPrice("$3.209") == .saved)
        #expect(settings.values.yourPrice.text == "$3.209")
        #expect(settings.setYourPrice("0.500") == .saved)
        #expect(settings.setYourPrice("20") == .saved)
        #expect(settings.values.yourPrice.text == "$20.000")
        for refused in ["0.499", "20.001", "abc", "0,5", "3.1999"] {
            #expect(settings.setYourPrice(refused) == .invalid("Enter a price from $0.500 to $20.000"), "\(refused)")
        }
        #expect(settings.values.yourPrice.text == "$20.000")
        // Emptied, it clears (anEmptiedYourPriceClearsTheGasPriceAsUseAveragesDoes).
        // A comma locale takes "3,199".
        let german = try CostsSettingsHarness(locale: Locale(identifier: "de_DE"))
        let inGerman = try german.settings()
        #expect(inGerman.setYourPrice("3,199") == .saved)
        inGerman.done()
        #expect(german.store.tripCosts(german.tripID).gasPrice?.milli == 3199)
    }

    @Test func anElectricTripsYourPriceIsPerKilowattHour() throws {
        let h = try CostsSettingsHarness()
        let leaf = Vehicle(name: "2024 Nissan Leaf", kind: .electric, fuelGrade: .electricity, kWhPer100Miles: 30)
        h.act { h.store.saveVehicle(leaf, makeDefault: false, actionName: CostsWords.addVehicle, undoManager: h.undo) }
        h.store.setLastPrice(milli: 150, for: .kilowattHours)
        let settings = try h.settings()
        #expect(settings.values.yourPrice.unit == "per gallon")
        settings.setVehicle(leaf.id)
        let empty = settings.values
        #expect(empty.vehicleText == "2024 Nissan Leaf" && empty.vehicleID == leaf.id)
        // No Fuel grade row, no regional rows, no second kWh row: Your price is the kWh price, with its own suggestion.
        #expect(empty.fuelGrade == nil && empty.fuelGrades.isEmpty && empty.regionalRows.isEmpty)
        #expect(empty.phevNote == nil)
        #expect(empty.yourPrice.label == "Your price" && empty.yourPrice.unit == "per kWh" && empty.yourPrice.text == nil)
        #expect(empty.yourPrice.suggestion == "Use $0.150 (last used)" && !empty.yourPrice.showsUseAverages)
        #expect(empty.yourPrice.spokenLabel == "Electricity price")
        settings.setFuelGrade(.premium)
        let message = "Enter a price from $0.010 to $2.000"
        #expect(settings.setYourPrice("2.001") == .invalid(message))
        #expect(settings.setYourPrice("0.009") == .invalid(message))
        #expect(settings.setYourPrice("3.199") == .invalid(message))
        #expect(settings.setYourPrice("0.010") == .saved)
        #expect(settings.setYourPrice("2") == .saved)
        #expect(settings.setYourPrice("0.16") == .saved)
        let field = settings.values.yourPrice
        #expect(field.text == "$0.160" && field.suggestion == nil && field.caption == nil && field.gradeNote == nil)
        settings.done()
        let stored = h.store.tripCosts(h.tripID)
        #expect(stored.vehicleID == leaf.id && stored.electricityPriceMilli == 160 && stored.fuelGrade == nil && stored.gasPrice == nil)
        #expect(h.store.lastPrices.electricityMilli == 160 && h.store.lastPrices.gasMilli == nil)
        // Its Clear empties the kWh price; the suggestion puts the last one back.
        let reopened = try h.settings()
        reopened.clearYourPrice()
        #expect(reopened.values.yourPrice.text == nil && reopened.values.yourPrice.suggestion == "Use $0.160 (last used)")
        reopened.useLastPrice()
        #expect(reopened.values.yourPrice.text == "$0.160")
        reopened.setVehicle(UUID())
        #expect(reopened.values.vehicleID == leaf.id)
    }

    /// A plug-in hybrid is costed on gas only: its Your price is per gallon, and no Electricity price row is shown while no cost
    /// reads one.
    @Test func aPlugInHybridIsCostedOnGasWithNoElectricityRow() throws {
        let h = try CostsSettingsHarness()
        let prius = Vehicle(name: "2024 Toyota Prius Prime", kind: .plugInHybrid, fuelGrade: .regular, combinedMPG: 52, kWhPer100Miles: 26)
        h.act { h.store.saveVehicle(prius, makeDefault: false, actionName: CostsWords.addVehicle, undoManager: h.undo) }
        let settings = try h.settings()
        #expect(settings.values.phevNote == nil)
        settings.setVehicle(prius.id)
        let values = settings.values
        #expect(values.phevNote == "Costed on gas only." && values.fuelGrades == [.regular, .midgrade, .premium])
        #expect(values.yourPrice.label == "Your price" && values.yourPrice.unit == "per gallon")
        #expect(settings.setYourPrice("3.199") == .saved)
        settings.done()
        let stored = h.store.tripCosts(h.tripID)
        #expect(stored.electricityPriceMilli == nil && stored.gasPrice?.milli == 3199 && stored.gasPrice?.grade == .regular)
    }

    @Test func changingTheVehicleClearsTheTripsGradeInOneStep() throws {
        let h = try CostsSettingsHarness { seed, montana in seed.trips[montana.trip.id] = TripCostFields(fuelGrade: .premium) }
        let truck = Vehicle(name: "2022 Ford F-250", kind: .diesel, fuelGrade: .diesel, combinedMPG: 18)
        h.act { h.store.saveVehicle(truck, makeDefault: false, actionName: CostsWords.addVehicle, undoManager: h.undo) }
        let settings = try h.settings()
        #expect(settings.values.fuelGrade == .premium)
        settings.setVehicle(truck.id)
        settings.done()
        let stored = h.store.tripCosts(h.tripID)
        #expect(stored.vehicleID == truck.id && stored.fuelGrade == nil)
        #expect(h.store.costingVehicle(forTrip: h.tripID)?.fuelGrade == .diesel)
        #expect(h.undo.undoActionName == "Trip Settings")
        // One undo puts both back.
        h.undo.undo()
        let restored = h.store.tripCosts(h.tripID)
        #expect(restored.vehicleID == nil && restored.fuelGrade == .premium)
        // Choosing the vehicle the trip is already costed on changes nothing: the trip keeps following the default, with its grade.
        let again = try h.settings()
        again.setVehicle(h.montana.seed.vehicles[0].vehicle.id)
        again.done()
        let kept = h.store.tripCosts(h.tripID)
        #expect(kept.vehicleID == nil && kept.fuelGrade == .premium)
        // No step: the last one is still the truck's addition.
        #expect(h.undo.undoActionName == CostsWords.addVehicle)
    }

    @Test func aTripGradeTheVehicleCannotTakeIsNotShown() throws {
        // Premium stored, and the Garage's default became a diesel truck under a trip that names no vehicle.
        let truck = Vehicle(name: "2022 Ford F-250", kind: .diesel, fuelGrade: .diesel, combinedMPG: 18)
        let h = try CostsSettingsHarness { seed, montana in
            seed.trips[montana.trip.id] = TripCostFields(fuelGrade: .premium)
            seed.vehicles = [GarageVehicle(vehicle: truck, isDefault: true, createdAt: .distantPast, updatedAt: .distantPast)]
        }
        let values = try h.settings().values
        #expect(values.vehicleText == "2022 Ford F-250" && values.fuelGrade == .diesel && values.fuelGrades == [.diesel])
        #expect(h.store.costingVehicle(forTrip: h.tripID)?.fuelGrade == .diesel)
        // A gas car seeded as Diesel: the store keeps it on Regular, its kind's first, and the row offers only its kind's grades.
        let odd = Vehicle(name: "Odd Gas", kind: .gas, fuelGrade: .diesel, combinedMPG: 30)
        let other = try CostsSettingsHarness { seed, _ in
            seed.vehicles = [GarageVehicle(vehicle: odd, isDefault: true, createdAt: .distantPast, updatedAt: .distantPast)]
        }
        let oddValues = try other.settings().values
        #expect(oddValues.fuelGrade == .regular && oddValues.fuelGrades == [.regular, .midgrade, .premium])
    }

    @Test func anUnsavedVehicleChangeShowsInTheSheetOnlyUntilCancel() throws {
        let h = try CostsSettingsHarness()
        let truck = Vehicle(name: "2022 Ford F-250", kind: .diesel, fuelGrade: .diesel, combinedMPG: 18)
        h.act { h.store.saveVehicle(truck, makeDefault: false, actionName: CostsWords.addVehicle, undoManager: h.undo) }
        let revision = h.store.revision
        let settings = try h.settings()
        settings.setVehicle(truck.id)
        let draft = settings.values
        #expect(draft.vehicleText == "2022 Ford F-250" && draft.vehicleID == truck.id)
        #expect(draft.fuelGrade == .diesel && draft.fuelGrades == [.diesel])
        // The store still costs the trip on the Camry.
        #expect(h.store.tripCosts(h.tripID) == .empty && h.store.costingVehicle(forTrip: h.tripID)?.name == "2023 Toyota Camry LE/SE")
        settings.cancel()
        let back = settings.values
        #expect(back.vehicleText == "2023 Toyota Camry LE/SE" && back.fuelGrade == .regular && back.fuelGrades == [.regular, .midgrade, .premium])
        #expect(h.store.revision == revision && h.store.tripCosts(h.tripID) == .empty)
    }

    @Test func customEconomyTakesOneDecimal() throws {
        let h = try CostsSettingsHarness()
        let settings = try h.settings()
        let empty = settings.values.customEconomy
        #expect(settings.values.basis == .combined && empty.text == nil && empty.label == "Custom" && empty.prompt == "Add" && empty.unit == "mpg")
        #expect(empty.spokenLabel == "Custom economy" && empty.spokenValue == "none entered, miles per gallon" && empty.caption == nil)
        settings.setBasis(.highway)
        #expect(settings.values.basis == .highway)
        // Custom with no figure would cost the trip at an unknown economy: refused in the Custom field's words; the field chooses it.
        #expect(settings.setBasis(.custom) == .invalid("Enter mpg from 1.0 to 200.0"))
        #expect(settings.values.basis == .highway)
        #expect(settings.setCustomMPG("27") == .saved)
        #expect(settings.values.basis == .custom && settings.values.customEconomy.text == "27.0")
        #expect(settings.setCustomMPG("27.5") == .saved)
        #expect(settings.values.customEconomy.text == "27.5" && settings.values.customEconomy.spokenValue == "27.5 miles per gallon")
        for refused in ["27.25", "0.9", "200.1", "abc"] {
            #expect(settings.setCustomMPG(refused) == .invalid("Enter mpg from 1.0 to 200.0"), "\(refused)")
        }
        #expect(settings.values.customEconomy.text == "27.5")
        // Both edges are taken.
        #expect(settings.setCustomMPG("1.0") == .saved && settings.values.customEconomy.text == "1.0")
        #expect(settings.setCustomMPG("27.5") == .saved)
        settings.done()
        #expect(h.store.tripCosts(h.tripID).fuelBasis == .custom && h.store.tripCosts(h.tripID).customMPG == 27.5)
        let reopened = try h.settings()
        #expect(reopened.setCustomMPG("200") == .saved)
        #expect(reopened.values.customEconomy.text == "200.0")
        // Emptied, the figure is cleared and a trip on Custom goes back to Combined (never costed at an unknown economy).
        #expect(reopened.setCustomMPG("  ") == .saved)
        #expect(reopened.values.customEconomy.text == nil && reopened.values.basis == .combined)
        #expect(reopened.setCustomMPG("200") == .saved && reopened.values.basis == .custom)
        #expect(reopened.setBasis(.combined) == .saved)
        // With a figure, Custom is a choice like the others.
        #expect(reopened.setBasis(.custom) == .saved && reopened.values.basis == .custom)
        #expect(reopened.setBasis(.combined) == .saved)
        reopened.done()
        #expect(h.store.tripCosts(h.tripID).fuelBasis == .combined && h.store.tripCosts(h.tripID).customMPG == 200)
    }

    @Test func refusalSentencesComeFromTheParsersOwnBounds() {
        #expect(EconomyInput.tenthsRange == 10...2_000 && MoneyInput.maxCents == 1_000_000_000_000)
        #expect(CostsWords.customMPGRangeMessage(locale: Locale(identifier: "en_US")) == "Enter mpg from 1.0 to 200.0")
        #expect(CostsWords.customMPGRangeMessage(locale: Locale(identifier: "de_DE")) == "Enter mpg from 1,0 to 200,0")
        #expect(CostsWords.moneyRangeMessage(locale: Locale(identifier: "en_US")) == "Enter an amount up to $10,000,000,000.00")
    }

    @Test func nightlyBudgetIsMoney() throws {
        let h = try CostsSettingsHarness()
        let settings = try h.settings()
        let none = settings.values.nightlyBudget
        #expect(none.label == "Nightly budget" && none.text == nil && none.prompt == "Add" && none.unit == "")
        #expect(none.spokenLabel == "Nightly budget" && none.spokenValue == "none entered, a night")
        #expect(settings.setNightlyBudget("200") == .saved)
        let budget = settings.values.nightlyBudget
        #expect(budget.text == "$200.00" && budget.spokenValue == "200 dollars a night")
        let message = "Enter an amount up to $10,000,000,000.00"
        for refused in ["189,50", "200.005", "10000000000.01", "abc"] {
            #expect(settings.setNightlyBudget(refused) == .invalid(message), "\(refused)")
        }
        #expect(settings.values.nightlyBudget.text == "$200.00")
        // The top edge is taken.
        #expect(settings.setNightlyBudget("10000000000") == .saved && settings.values.nightlyBudget.text == "$10,000,000,000.00")
        #expect(settings.setNightlyBudget("200") == .saved)
        settings.done()
        #expect(h.store.tripCosts(h.tripID).nightlyBudgetCents == 20_000)
        let reopened = try h.settings()
        #expect(reopened.setNightlyBudget("0") == .saved)
        #expect(reopened.values.nightlyBudget.text == nil && reopened.values.nightlyBudget.spokenValue == "none entered, a night")
        reopened.done()
        #expect(h.store.tripCosts(h.tripID).nightlyBudgetCents == nil)
        // Emptied (blank or spaces), it clears too.
        let again = try h.settings()
        #expect(again.setNightlyBudget("180") == .saved && again.setNightlyBudget("  ") == .saved)
        #expect(again.values.nightlyBudget.text == nil)
        #expect(again.setNightlyBudget("180") == .saved && again.setNightlyBudget("") == .saved && again.values.nightlyBudget.text == nil)
    }

    @Test func folderAndStartPlace() throws {
        let h = try CostsSettingsHarness()
        let scouting = h.act { h.library.folders.create(name: "Scouting", kind: .trips).id }
        let spots = h.act { h.library.folders.create(name: "Spots", kind: .locations).id }
        let home = h.act {
            h.library.places.createUserSpot(name: "Home Base", coordinate: Coordinate(latitude: 47.5, longitude: -111.3),
                                            timeZoneIdentifier: "America/Denver").id
        }
        let settings = try h.settings()
        #expect(settings.values.folders == [TripSettingsValues.Folder(id: nil, name: "None"), TripSettingsValues.Folder(id: scouting, name: "Scouting")])
        settings.setFolder(scouting)
        settings.setFolder(spots)
        settings.setStartPlace(home)
        settings.setStartPlace(UUID())
        #expect(settings.values.folderID == scouting && settings.values.startPlaceText == "Home Base")
        settings.done()
        let trip = try #require(h.library.trips.value(id: h.tripID))
        #expect(trip.folderID == scouting && trip.startPlaceID == home)
        #expect(h.undo.undoActionName == "Trip Settings")
        let reopened = try h.settings()
        reopened.setStartPlace(nil)
        #expect(reopened.values.startPlaceText == "None: the first stop")
    }

    @Test func shownInReadsTheLocale() throws {
        let us = try CostsSettingsHarness().settings().values
        #expect(us.unitsText == "Miles" && us.timeFormatText == "12-hour")
        #expect(us.timeZonesNote == "Times are shown in each stop's own time zone.")
        let clock24 = try CostsSettingsHarness(locale: Locale(identifier: "en_US@hours=h23")).settings().values
        #expect(clock24.unitsText == "Miles" && clock24.timeFormatText == "24-hour")
        let german = try CostsSettingsHarness(locale: Locale(identifier: "de_DE")).settings().values
        #expect(german.unitsText == "Kilometers" && german.timeFormatText == "24-hour")
    }

    @Test func hasChangesFollowsTheDraftAgainstWhatTheSheetOpenedOn() throws {
        let typed = TypedPrice(milli: 3199, setAt: Date(timeIntervalSince1970: 1_812_600_000), grade: .regular)
        let h = try CostsSettingsHarness { seed, montana in seed.trips[montana.trip.id] = TripCostFields(gasPrice: typed) }
        let truck = Vehicle(name: "2022 Ford F-250", kind: .diesel, fuelGrade: .diesel, combinedMPG: 18)
        h.act { h.store.saveVehicle(truck, makeDefault: false, actionName: CostsWords.addVehicle, undoManager: h.undo) }
        let settings = try h.settings()
        #expect(!settings.hasChanges)
        // A field typed back to its first text.
        settings.setName("Glacier Loop")
        #expect(settings.hasChanges)
        settings.setName("Montana Loop")
        #expect(!settings.hasChanges)
        // A vehicle chosen and then chosen back: its stored choice and grade come back with it.
        settings.setVehicle(truck.id)
        #expect(settings.hasChanges)
        settings.setVehicle(h.montana.seed.vehicles[0].vehicle.id)
        #expect(!settings.hasChanges && settings.values.vehicleID == h.montana.seed.vehicles[0].vehicle.id)
        // The same price typed again, for the same grade, keeps its first date.
        #expect(settings.setYourPrice("3.199") == .saved)
        #expect(!settings.hasChanges && settings.values.yourPrice.caption == "entered Jun 9")
        // Done, then Cancel, each leave nothing pending.
        settings.setDayStart(LocalTime(hour: 6, minute: 0))
        #expect(settings.hasChanges)
        settings.done()
        #expect(!settings.hasChanges && h.store.tripCosts(h.tripID).dayStartMinutes == 360)
        settings.setDayCount(1)
        #expect(settings.hasChanges)
        settings.cancel()
        #expect(!settings.hasChanges)
    }

    @Test func anEmptiedYourPriceClearsTheGasPriceAsUseAveragesDoes() throws {
        let typed = TypedPrice(milli: 3199, setAt: Date(timeIntervalSince1970: 1_812_600_000), grade: .regular)
        let h = try CostsSettingsHarness { seed, montana in seed.trips[montana.trip.id] = TripCostFields(gasPrice: typed) }
        let settings = try h.settings()
        #expect(settings.values.yourPrice.text == "$3.199")
        #expect(settings.setYourPrice("  ") == .saved)
        #expect(settings.values.yourPrice.text == nil && !settings.values.yourPrice.showsUseAverages)
        settings.done()
        #expect(h.store.tripCosts(h.tripID).gasPrice == nil && h.undo.undoActionName == "Trip Settings")
        // Every leg takes the regional average again.
        #expect(h.costs.bar?.fuel.value == "$48.64")
        h.undo.undo()
        #expect(h.store.tripCosts(h.tripID).gasPrice == typed)
    }

    @Test func anEmptiedKilowattHourPriceClearsItAndTheElectricTripsFuelReadsADash() throws {
        let leaf = Vehicle(name: "2024 Nissan Leaf", kind: .electric, fuelGrade: .electricity, kWhPer100Miles: 30)
        let h = try CostsSettingsHarness { seed, montana in
            seed.vehicles = [GarageVehicle(vehicle: leaf, isDefault: true, createdAt: .distantPast, updatedAt: .distantPast)]
            seed.trips[montana.trip.id] = TripCostFields(electricityPriceMilli: 160)
        }
        let priced = try #require(h.costs.bar?.fuel.value)
        #expect(priced != "–")
        let settings = try h.settings()
        #expect(settings.values.yourPrice.text == "$0.160")
        #expect(settings.setYourPrice("") == .saved)
        #expect(settings.values.yourPrice.text == nil && settings.hasChanges)
        settings.done()
        #expect(h.store.tripCosts(h.tripID).electricityPriceMilli == nil && h.undo.undoActionName == "Trip Settings")
        #expect(h.costs.bar?.fuel.value == "–")
        // One Undo puts the price back, and with it the figure.
        h.undo.undo()
        h.costs.refresh()
        #expect(h.store.tripCosts(h.tripID).electricityPriceMilli == 160 && h.costs.bar?.fuel.value == priced)
    }

    /// A plug-in hybrid's stored kWh price, with its row hidden, is left alone: no cost reads it, and Done after another change keeps it
    /// as stored.
    @Test func aPlugInHybridsStoredElectricityPriceStaysStoredAndUnread() throws {
        let prius = Vehicle(name: "2024 Toyota Prius Prime", kind: .plugInHybrid, fuelGrade: .regular, combinedMPG: 52, kWhPer100Miles: 26)
        let garage = [GarageVehicle(vehicle: prius, isDefault: true, createdAt: .distantPast, updatedAt: .distantPast)]
        let h = try CostsSettingsHarness { seed, montana in
            seed.vehicles = garage
            seed.trips[montana.trip.id] = TripCostFields(electricityPriceMilli: 160)
        }
        // Unread: the trip's Fuel is the same figure as the same trip's with no kWh price stored.
        let without = try CostsSettingsHarness { seed, _ in seed.vehicles = garage }
        let fuel = try #require(h.costs.bar?.fuel.value)
        #expect(fuel == without.costs.bar?.fuel.value && fuel != CostsText.unknown)
        let settings = try h.settings()
        // Its Your price is the gas price, unset here; the kWh price is shown nowhere.
        #expect(settings.values.yourPrice.unit == "per gallon" && settings.values.yourPrice.text == nil)
        #expect(settings.setNightlyBudget("200") == .saved)
        settings.done()
        let stored = h.store.tripCosts(h.tripID)
        #expect(stored.electricityPriceMilli == 160 && stored.nightlyBudgetCents == 20_000)
    }

    @Test func startPlaceChoicesAreTheTripsStopsThenTheSavedPlaces() throws {
        let h = try CostsSettingsHarness()
        let home = h.act {
            h.library.places.createUserSpot(name: "Home Base", coordinate: Coordinate(latitude: 47.5, longitude: -111.3),
                                            timeZoneIdentifier: "America/Denver").id
        }
        let settings = try h.settings()
        let choices = settings.values.startPlaces
        // None first; the lodging's place before the other stops'; each place once.
        let names = choices.map { $0.name }
        #expect(Array(names.prefix(6)) == ["None: the first stop", "Lodge at Whitefish Lake", "Logan Pass", "Libby", "Sandpoint", "Spokane"])
        #expect(choices.first?.id == nil && names.contains("Home Base"))
        #expect(Set(choices.compactMap { $0.id }).count == choices.count - 1)
        let lodgePlace = try #require(h.stop(h.lodge)?.place.id)
        settings.setStartPlace(lodgePlace)
        #expect(settings.values.startPlaceID == lodgePlace && settings.values.startPlaceText == "Lodge at Whitefish Lake")
        settings.setStartPlace(home)
        settings.done()
        #expect(h.library.trips.value(id: h.tripID)?.startPlaceID == home)
        #expect(try h.settings().values.startPlaceID == home)
    }

    @Test func overridesSummaryNamesTheDaysWithTheirOwnStart() throws {
        // A day past the trip's last is not counted: day index 7 on the 2-day trip.
        let h = try CostsSettingsHarness { seed, montana in
            seed.trips[montana.trip.id] = TripCostFields(dayStartOverrides: [1: 315, 7: 300])
        }
        let settings = try h.settings()
        #expect(settings.values.overridesSummary == "Day 2")
        settings.setDayStart(onDay: 1, to: nil)
        #expect(settings.values.overridesSummary == "None")
        settings.setDayCount(6)
        settings.setDayStart(onDay: 1, to: LocalTime(hour: 6, minute: 0))
        settings.setDayStart(onDay: 4, to: LocalTime(hour: 7, minute: 0))
        #expect(settings.values.overridesSummary == "Days 2 and 5")
        settings.setDayStart(onDay: 0, to: LocalTime(hour: 5, minute: 0))
        #expect(settings.values.overridesSummary == "3 days")
        // A shorter draft drops the days it no longer has from the summary too.
        settings.setDayCount(2)
        #expect(settings.values.overridesSummary == "Days 1 and 2")
        #expect(CostsWords.overridesSummary(dayIndexes: [4, 1]) == "Days 2 and 5" && CostsWords.overridesSummary(dayIndexes: []) == "None")
    }

    @Test func aStartForADayPastTheTripIsNeverWrittenBack() throws {
        // A stale start for day 10 of the 2-day trip, stored by another holder, is dropped once any day's start is written.
        let h = try CostsSettingsHarness { seed, montana in seed.trips[montana.trip.id] = TripCostFields(dayStartOverrides: [9: 300]) }
        let settings = try h.settings()
        settings.setDayStart(onDay: 0, to: LocalTime(hour: 7, minute: 0))
        settings.done()
        #expect(h.store.tripCosts(h.tripID).dayStartOverrides == [0: 420])
        // Two windows: this sheet opens on 3 days, another shortens the trip to 2, and this one sets day 3's start: it is not written.
        let record = try #require(h.library.trips.trip(id: h.tripID))
        let start = try #require(h.library.trips.value(id: h.tripID)).startDay
        h.act { h.library.trips.setDates(record, startDay: start, dayCount: 3) }
        let wide = try h.settings()
        h.act { h.library.trips.setDates(record, startDay: start, dayCount: 2) }
        wide.setDayStart(onDay: 2, to: LocalTime(hour: 6, minute: 0))
        wide.done()
        #expect(h.store.tripCosts(h.tripID).dayStartOverrides == [0: 420] && h.library.trips.value(id: h.tripID)?.dayCount == 2)
    }

    @Test func doneNeverWritesCustomWithNoFigureWhenTwoWindowsCross() throws {
        // Saved on Combined with a Custom figure kept. Window A chooses Custom; window B empties the figure and is done first.
        let h = try CostsSettingsHarness { seed, montana in seed.trips[montana.trip.id] = TripCostFields(customMPG: 27.5) }
        let a = try h.settings(), b = try h.settings()
        #expect(a.setBasis(.custom) == .saved)
        #expect(b.setCustomMPG("") == .saved)
        b.done()
        #expect(h.store.tripCosts(h.tripID).customMPG == nil)
        a.done()
        // A's Custom met no figure: the basis written is the emptied field's fallback, Combined (nil), never Custom without a figure.
        let stored = h.store.tripCosts(h.tripID)
        #expect(stored.fuelBasis != .custom && stored.customMPG == nil)
    }

    @Test func emptyingCustomMovesTheDraftOffCustomWhichTheScreenCanSee() throws {
        // What the screen reads before and after the commit that leaving forces: `values.basis`.
        let h = try CostsSettingsHarness { seed, montana in seed.trips[montana.trip.id] = TripCostFields(fuelBasis: .custom, customMPG: 27.5) }
        let settings = try h.settings()
        #expect(settings.values.basis == .custom && settings.values.customEconomy.text == "27.5")
        #expect(settings.setCustomMPG("") == .saved)
        #expect(settings.values.basis == .combined && settings.values.customEconomy.text == nil && settings.hasChanges)
        // Typing a figure back takes Custom back, and nothing reads as changed.
        #expect(settings.setCustomMPG("27.5") == .saved)
        #expect(settings.values.basis == .custom && !settings.hasChanges)
    }

    @Test func theChoosersRowsSpeakNoDefaultMarkTheyDoNotDraw() throws {
        let h = try CostsSettingsHarness()
        let values = try h.settings().values
        // One builder for the sheet's chooser and the one opened from Summary and the Costs bar, which needs no sheet; both check the
        // vehicle the trip is costed on.
        #expect(values.vehicleRows == GarageModel.chooserRows(h.store.vehicles, locale: h.locale))
        #expect(values.vehicleID == h.store.costingVehicle(forTrip: h.tripID)?.id)
        let chooser = try #require(values.vehicleRows.first)
        let garage = GarageModel.row(h.store.vehicles[0], locale: h.locale)
        // The same Camry, the Garage's default: the Garage's row says so; the chooser's, which draws no default mark, does not.
        #expect(garage.spoken.contains("Default vehicle") && !chooser.spoken.contains("Default vehicle"))
        #expect(chooser.title == garage.title && chooser.detail == garage.detail && !chooser.isDefault)
    }

    /// Each day's start is its own field: two sheets open at once, each setting another day, keep both; a day one
    /// sheet removes goes, and a day the other changes keeps its change.
    @Test func twoSheetsThatEachSetADaysStartKeepBoth() throws {
        let h = try CostsSettingsHarness()
        let longer = try h.settings()
        longer.setDayCount(6)
        longer.done()
        let a = try h.settings(), b = try h.settings()
        a.setDayStart(onDay: 1, to: LocalTime(hour: 7, minute: 0))
        b.setDayStart(onDay: 4, to: LocalTime(hour: 6, minute: 0))
        a.done()
        b.done()
        #expect(h.store.tripCosts(h.tripID).dayStartOverrides == [1: 420, 4: 360])
        let c = try h.settings(), d = try h.settings()
        c.setDayStart(onDay: 1, to: nil)
        d.setDayStart(onDay: 4, to: LocalTime(hour: 5, minute: 30))
        c.done()
        d.done()
        #expect(h.store.tripCosts(h.tripID).dayStartOverrides == [4: 330])
    }

    /// A vehicle chosen through the cost model (the chooser outside the sheet, in another window) while this sheet is open is not
    /// written back by its Done, nor is the grade that choice cleared: Done writes only what the sheet changed.
    @Test func aVehicleChosenOutsideAnOpenSheetIsNotWrittenBackByItsDone() throws {
        let h = try CostsSettingsHarness { seed, montana in seed.trips[montana.trip.id] = TripCostFields(fuelGrade: .premium) }
        let truck = Vehicle(name: "2022 Ford F-250", kind: .diesel, fuelGrade: .diesel, combinedMPG: 18)
        h.act { h.store.saveVehicle(truck, makeDefault: false, actionName: CostsWords.addVehicle, undoManager: h.undo) }
        let settings = try h.settings()
        h.act { h.costs.setVehicle(truck.id) }
        #expect(h.store.tripCosts(h.tripID).vehicleID == truck.id && h.store.tripCosts(h.tripID).fuelGrade == nil)
        // The sheet changes only the nightly budget.
        #expect(settings.setNightlyBudget("200") == .saved)
        settings.done()
        let fields = h.store.tripCosts(h.tripID)
        #expect(fields.vehicleID == truck.id && fields.fuelGrade == nil && fields.nightlyBudgetCents == 20_000)
        #expect(settings.values.vehicleID == truck.id)
        // One undo takes back the sheet's budget only.
        h.undo.undo()
        #expect(h.store.tripCosts(h.tripID).vehicleID == truck.id && h.store.tripCosts(h.tripID).nightlyBudgetCents == nil)
    }

    /// "Drive into a new area" is not placed until the scheduler reads it (DESIGN 2.13), so nothing calls its setter: the draft keeps the stored
    /// default as it is, and Done after another change leaves it exactly as stored, none and an explicit Morning Of included.
    @Test func doneLeavesTheUnplacedTransferDefaultExactlyAsStored() throws {
        for stored in [nil, .eveningBefore, .morning] as [TransferTiming?] {
            let h = try CostsSettingsHarness { seed, montana in seed.trips[montana.trip.id] = TripCostFields(transferTimingDefault: stored) }
            let settings = try h.settings()
            #expect(settings.setNightlyBudget("200") == .saved)
            settings.done()
            let fields = h.store.tripCosts(h.tripID)
            #expect(fields.transferTimingDefault == stored && fields.nightlyBudgetCents == 20_000, "\(String(describing: stored))")
        }
    }

    @Test func aTripThatIsGoneHasNoSettings() throws {
        let h = try CostsSettingsHarness()
        #expect(TripSettingsModel(tripID: UUID(), library: h.library, store: h.store, costs: h.costs, now: h.clock, timeZone: h.denver,
                                  locale: h.locale) == nil)
    }

    /// The trip deleted in another window while the sheet is open: Done writes nothing to either store, makes no step and remembers no
    /// price, and the trip is not made again.
    @Test func doneWritesNothingOnceTheTripIsGone() throws {
        let h = try CostsSettingsHarness()
        let settings = try h.settings()
        settings.setName("Glacier Loop")
        #expect(settings.setYourPrice("3.199") == .saved)
        try h.deleteTripElsewhere()
        let held = h.store.contents, revision = h.store.revision, library = h.library.revision
        settings.done()
        #expect(h.store.contents == held && h.store.revision == revision && h.library.revision == library && !h.undo.canUndo)
        #expect(h.library.trips.value(id: h.tripID) == nil && h.store.lastPrices == LastPrices())
    }

    /// The sheet chooses another vehicle, and then another window sets the trip's own grade before Done: the sheet still shows the new
    /// vehicle's grade, and Done writes the vehicle with no grade of the trip's own, so the trip is costed at the new vehicle's grade,
    /// never the other window's (2.13: changing the vehicle clears the trip's own grade in the same undo step). One Undo puts back the
    /// grade the other window set.
    @Test func aVehicleChosenHereClearsAGradeSetElsewhereWhileTheSheetWasOpen() throws {
        let civic = Vehicle(name: "2022 Honda Civic", kind: .gas, fuelGrade: .regular, combinedMPG: 36)
        let h = try CostsSettingsHarness { seed, montana in
            seed.vehicles.append(GarageVehicle(vehicle: civic, isDefault: false, createdAt: montana.now, updatedAt: montana.now))
        }
        let settings = try h.settings()
        settings.setVehicle(civic.id)
        let premium = TripCostFields(fuelGrade: .premium)
        h.act { h.store.setTripCosts(premium, for: h.tripID, actionName: CostsWords.tripSettings, undoManager: h.undo) }
        #expect(settings.values.vehicleID == civic.id && settings.values.fuelGrade == .regular)
        settings.done()
        let stored = h.store.tripCosts(h.tripID)
        #expect(stored.vehicleID == civic.id && stored.fuelGrade == nil)
        #expect(h.store.costingVehicle(forTrip: h.tripID)?.fuelGrade == .regular && h.undo.undoActionName == "Trip Settings")
        h.undo.undo()
        #expect(h.store.tripCosts(h.tripID) == premium)
    }

    /// The sheet shows the trip as Done would leave it: a Your price typed in another window while the sheet is open, in a field he has
    /// not touched, shows in the sheet and is not his change (Cancel asks nothing), and typed again it keeps its date. Done, used for
    /// another row, writes nothing to that field. Use Averages on that price in a sheet that opened with none clears it at Done.
    @Test func aPriceTypedElsewhereShowsInTheOpenSheet() throws {
        let h = try CostsSettingsHarness()
        let untouched = try h.settings(), cleared = try h.settings()
        let typed = TypedPrice(milli: 3199, setAt: Date(timeIntervalSince1970: 1_812_600_000), grade: .regular)
        h.act {
            h.store.setTripCosts(TripCostFields(gasPrice: typed), for: h.tripID, actionName: CostsWords.changeGasPrice, undoManager: h.undo)
        }
        let field = untouched.values.yourPrice
        #expect(field.text == "$3.199" && field.caption == "entered Jun 9" && field.showsUseAverages && !untouched.hasChanges)
        #expect(untouched.setYourPrice("3.199") == .saved && !untouched.hasChanges)
        untouched.setName("Glacier Loop")
        untouched.done()
        #expect(h.store.tripCosts(h.tripID).gasPrice == typed && h.store.lastPrices == LastPrices())
        cleared.clearYourPrice()
        #expect(cleared.values.yourPrice.text == nil && cleared.hasChanges)
        cleared.done()
        #expect(h.store.tripCosts(h.tripID).gasPrice == nil && h.library.trips.value(id: h.tripID)?.name == "Glacier Loop")
    }

    /// A Your price he typed stands over one typed in another window after it: the field he changed shows his, and Done writes it, the
    /// last writer on that field, as everywhere else. One Undo puts back the other window's.
    @Test func aPriceHeTypedStandsOverOneTypedElsewhere() throws {
        let h = try CostsSettingsHarness()
        let settings = try h.settings()
        #expect(settings.setYourPrice("3.299") == .saved)
        let typed = TypedPrice(milli: 3199, setAt: Date(timeIntervalSince1970: 1_812_600_000), grade: .regular)
        h.act {
            h.store.setTripCosts(TripCostFields(gasPrice: typed), for: h.tripID, actionName: CostsWords.changeGasPrice, undoManager: h.undo)
        }
        #expect(settings.values.yourPrice.text == "$3.299" && settings.hasChanges)
        settings.done()
        #expect(h.store.tripCosts(h.tripID).gasPrice?.milli == 3299 && h.store.lastPrices.gasMilli == 3299)
        h.undo.undo()
        #expect(h.store.tripCosts(h.tripID).gasPrice == typed)
    }

    /// "Use $3.098 (last used)" is offered only while the field is empty: a price typed in another window while the sheet is open
    /// withdraws the offer, so Done cannot write the last price over it. A last price he chose before that stands, as any change of his
    /// does.
    @Test func aPriceTypedElsewhereWithdrawsTheLastPriceOffer() throws {
        let h = try CostsSettingsHarness(regional: .off) { seed, _ in seed.lastPrices = LastPrices(gasMilli: 3098) }
        let untouched = try h.settings(), chosen = try h.settings()
        #expect(untouched.values.yourPrice.suggestion == "Use $3.098 (last used)")
        chosen.useLastPrice()
        let typed = TypedPrice(milli: 3199, setAt: Date(timeIntervalSince1970: 1_812_600_000), grade: .regular)
        h.act {
            h.store.setTripCosts(TripCostFields(gasPrice: typed), for: h.tripID, actionName: CostsWords.changeGasPrice, undoManager: h.undo)
        }
        #expect(untouched.values.yourPrice.text == "$3.199" && untouched.values.yourPrice.suggestion == nil)
        #expect(chosen.values.yourPrice.text == "$3.098")
        #expect(untouched.setNightlyBudget("200") == .saved)
        untouched.done()
        #expect(h.store.tripCosts(h.tripID).gasPrice == typed && h.store.tripCosts(h.tripID).nightlyBudgetCents == 20_000)
        chosen.done()
        #expect(h.store.tripCosts(h.tripID).gasPrice?.milli == 3098 && h.store.tripCosts(h.tripID).nightlyBudgetCents == 20_000)
    }

    /// "Use $3.098 (last used)" is decided when it is tapped, not when it was drawn: the sheet drew the offer, another window typed a
    /// price before the tap landed, and the tap writes nothing over it; Done leaves the other window's price.
    @Test func aTapOnALastPriceOfferWithdrawnSinceItWasDrawnWritesNothing() throws {
        let h = try CostsSettingsHarness(regional: .off) { seed, _ in seed.lastPrices = LastPrices(gasMilli: 3098) }
        let settings = try h.settings()
        #expect(settings.values.yourPrice.suggestion == "Use $3.098 (last used)")
        let typed = TypedPrice(milli: 3199, setAt: h.montana.typedAt, grade: .regular)
        h.store.setTripCosts(TripCostFields(gasPrice: typed), for: h.tripID, actionName: CostsWords.changeGasPrice, undoManager: nil)
        settings.useLastPrice()
        #expect(settings.values.yourPrice.text == "$3.199" && !settings.hasChanges)
        settings.done()
        #expect(h.store.tripCosts(h.tripID).gasPrice == typed && !h.undo.canUndo)
    }

    /// The sheet is drawn from one look at the trip as stored: drawing it once asks for the trip once, however many rows it shows, and
    /// so does drawing it again after a change.
    @Test func drawingTheSheetLooksAtTheStoredTripOnce() throws {
        let h = try CostsSettingsHarness()
        let counting = CostsCountingStore(h.store)
        let settings = try h.settings(counting: counting)
        let opened = counting.tripReads
        _ = settings.values
        #expect(counting.tripReads == opened + 1)
        settings.setName("Glacier Loop")
        let changed = counting.tripReads
        _ = settings.values
        #expect(counting.tripReads == changed + 1)
    }

    /// Rows drawn together cannot disagree, because they are built from the same one look at the trip: another window types a Your price
    /// the moment the sheet has looked, and that drawing shows no price and the regional average, both from before the price; the next
    /// drawing shows the price and no regional average, both from after it.
    @Test func rowsDrawnTogetherAgreeWhenAnotherWindowWritesMeanwhile() throws {
        let h = try CostsSettingsHarness()
        let counting = CostsCountingStore(h.store)
        let settings = try h.settings(counting: counting)
        let typed = TypedPrice(milli: 3199, setAt: h.montana.typedAt, grade: .regular)
        counting.afterRead = {
            h.store.setTripCosts(TripCostFields(gasPrice: typed), for: h.tripID, actionName: CostsWords.changeGasPrice, undoManager: nil)
        }
        let during = settings.values
        #expect(during.yourPrice.text == nil && during.regionalRows == ["EIA Rocky Mountain average, week of Jun 7"])
        let after = settings.values
        #expect(after.yourPrice.text == "$3.199" && after.regionalRows.isEmpty)
    }

    /// "Your $3.098 was for Regular" under the field: the price was typed for another grade than the draft's, so the costs will pass it
    /// over, as the Costs bar says. A price typed now is recorded for the draft's grade and says nothing.
    @Test func aYourPriceTypedForAnotherGradeSaysSo() throws {
        let h = try CostsSettingsHarness { seed, montana in
            seed.trips[montana.trip.id] = TripCostFields(gasPrice: TypedPrice(milli: 3098, setAt: montana.typedAt, grade: .regular))
        }
        let settings = try h.settings()
        #expect(settings.values.yourPrice.gradeNote == nil)
        settings.setFuelGrade(.premium)
        #expect(settings.values.yourPrice.gradeNote == "Your $3.098 was for Regular")
        #expect(settings.setYourPrice("3.599") == .saved && settings.values.yourPrice.gradeNote == nil)
    }

    /// A new start date is written at Done as the sheet's one step, and one Undo puts the old one back.
    @Test func aNewStartDateIsWrittenAtDone() throws {
        let h = try CostsSettingsHarness()
        let before = try #require(h.library.trips.value(id: h.tripID)).startDay
        let july = LocalDay(year: 2027, month: 7, day: 1)
        let settings = try h.settings()
        settings.setStartDay(july)
        #expect(settings.values.startDay == july && h.library.trips.value(id: h.tripID)?.startDay == before)
        settings.done()
        #expect(h.library.trips.value(id: h.tripID)?.startDay == july && h.undo.undoActionName == "Trip Settings" && h.store.revision == 0)
        h.undo.undo()
        #expect(h.library.trips.value(id: h.tripID)?.startDay == before && !h.undo.canUndo)
    }

    /// Folder None unfiles the trip. A folder chosen here and deleted in another window before Done is not written: the trip stays where
    /// it is, and the rest of the sheet is written.
    @Test func unfilingAndAFolderDeletedElsewhere() throws {
        let h = try CostsSettingsHarness()
        let scouting = h.act { h.library.folders.create(name: "Scouting", kind: .trips) }
        let record = try #require(h.library.trips.trip(id: h.tripID))
        h.act { h.library.folders.moveTrips([record], to: scouting, index: nil) }
        let unfile = try h.settings()
        unfile.setFolder(nil)
        unfile.done()
        #expect(h.library.trips.value(id: h.tripID)?.folderID == nil && h.undo.undoActionName == "Trip Settings")
        h.undo.undo()
        #expect(h.library.trips.value(id: h.tripID)?.folderID == scouting.id)
        let glacier = h.act { h.library.folders.create(name: "Glacier", kind: .trips) }
        let refile = try h.settings()
        refile.setFolder(glacier.id)
        refile.setName("Glacier Loop")
        h.act { h.library.folders.delete(glacier) }
        refile.done()
        let trip = try #require(h.library.trips.value(id: h.tripID))
        #expect(trip.folderID == scouting.id && trip.name == "Glacier Loop")
    }

    /// A start place chosen here and deleted in another window before Done is not written, so the trip never names a place that is
    /// gone; with nothing else changed, Done makes no step.
    @Test func aStartPlaceDeletedElsewhereIsNotWritten() throws {
        let h = try CostsSettingsHarness()
        let home = h.act {
            h.library.places.createUserSpot(name: "Home Base", coordinate: Coordinate(latitude: 47.5, longitude: -111.3),
                                            timeZoneIdentifier: "America/Denver")
        }
        let own = try #require(h.library.trips.value(id: h.tripID)?.startPlaceID)
        let settings = try h.settings()
        settings.setStartPlace(home.id)
        h.act { h.library.places.deletePlace(home) }
        settings.done()
        #expect(h.library.trips.value(id: h.tripID)?.startPlaceID == own)
        // The last step is still the other window's deletion: no empty step named "Trip Settings".
        #expect(h.undo.undoActionName == StoreAction.deletePlace.rawValue)
    }

    /// A plug-in hybrid is costed on gas: emptying its Your price in the sheet clears the gas price, and its stored kWh price, read by
    /// nothing, stays.
    @Test func aPlugInHybridsEmptiedYourPriceClearsOnlyItsGasPrice() throws {
        let prius = Vehicle(name: "2024 Toyota Prius Prime", kind: .plugInHybrid, fuelGrade: .regular, combinedMPG: 52, kWhPer100Miles: 26)
        let h = try CostsSettingsHarness { seed, montana in
            seed.vehicles = [GarageVehicle(vehicle: prius, isDefault: true, createdAt: .distantPast, updatedAt: .distantPast)]
            seed.trips[montana.trip.id] = TripCostFields(gasPrice: TypedPrice(milli: 3199, setAt: montana.typedAt, grade: .regular),
                                                         electricityPriceMilli: 160)
        }
        let settings = try h.settings()
        #expect(settings.values.yourPrice.text == "$3.199" && settings.setYourPrice("") == .saved)
        settings.done()
        let stored = h.store.tripCosts(h.tripID)
        #expect(stored.gasPrice == nil && stored.electricityPriceMilli == 160 && h.undo.undoActionName == "Trip Settings")
    }
}
