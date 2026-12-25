import Foundation
import Testing
import IterCosts
import IterModel
import IterPlan
@testable import IterFeatures

/// The fuel range check and Route rows' models on the Montana sample (DESIGN 2.13, 6.7, R12-1, R13-2, R14-2): the three stored fields, Trip
/// Settings' Fuel range check and Route rows, and the Day pane's warnings from the trip's cost model. Montana's legs are 175.0, 58.4, 89.6,
/// 105.3 and 72.9 mi (281.6, 94.0, 144.2, 169.5 and 117.3 km), driven on days 0, 0, 1, 1, 1; Libby, the third stop, is its Fuel stop. The
/// Camry with Toyota's 15.8 gal is about 429 mi at 15% (429.76), 252 at 50% (252.8), 691 km at 15% (691.63). Every figure is traced by
/// hand. Nothing waits: Done recomputes the costs in the same turn (`refresh()`), and `update` recomputes at once.
@MainActor
@Suite struct CostsFuelRangeModelTests {
    /// The sample with the Camry's tank and `fields` on the trip.
    func harness(tank: Double? = 15.8, locale: Locale = Locale(identifier: "en_US"), fields: TripCostFields = .empty,
                 stops edit: (inout [UUID: StopCostFields], MontanaCosts) -> Void = { _, _ in }) throws -> CostsSettingsHarness {
        try CostsSettingsHarness(locale: locale) { seed, montana in
            seed.vehicles[0].vehicle.tankGallons = tank
            seed.trips[montana.trip.id] = fields
            edit(&seed.stops, montana)
        }
    }

    func flags(_ h: CostsSettingsHarness) -> [[DayPaneFlag]] { h.costs.days.map(\.fuelRangeFlags) }

    // MARK: Trip Settings

    /// 2.13: Off, or 0% to 50% in steps of 5, 15% when turned on. Each press goes one step; at 50% and at 0% the press in that direction does
    /// nothing; a press while off does nothing.
    @Test func theCheckTurnsOnAt15AndStepsBy5() throws {
        let settings = try harness().settings()
        let camryID = try #require(settings.values.vehicleID)
        #expect(settings.values.fuelRange == FuelRangeRowValue(reserve: nil, reserveText: nil, needs: nil, vehicleID: camryID, foot: nil))
        settings.stepFuelReserve(up: true)
        #expect(settings.values.fuelRange?.isOn == false, "no reserve while off")
        settings.setFuelRangeCheck(true)
        #expect(settings.values.fuelRange?.reserve == 15 && settings.values.fuelRange?.reserveText == "15%")
        #expect(settings.values.fuelRange?.foot == "Assumes a full tank when the trip starts and at each Fuel stop.")
        settings.stepFuelReserve(up: true)
        #expect(settings.values.fuelRange?.reserveText == "20%")
        for _ in 0..<7 { settings.stepFuelReserve(up: true) }
        #expect(settings.values.fuelRange?.reserveText == "50%", "six presses reach 50%; the seventh does nothing")
        for _ in 0..<11 { settings.stepFuelReserve(up: false) }
        #expect(settings.values.fuelRange?.reserveText == "0%", "ten presses reach 0%; the eleventh does nothing")
        settings.setFuelRangeCheck(true)
        #expect(settings.values.fuelRange?.reserveText == "0%", "turning on a check already on changes nothing")
        settings.setFuelRangeCheck(false)
        #expect(settings.values.fuelRange?.isOn == false && settings.values.fuelRange?.reserveText == nil && settings.values.fuelRange?.foot == nil)
        settings.setFuelRangeCheck(true)
        #expect(settings.values.fuelRange?.reserveText == "15%", "on again starts at 15%")
        #expect(FuelRangeRowValue.reserves == [0, 5, 10, 15, 20, 25, 30, 35, 40, 45, 50])
    }

    /// A stored reserve off the steps is shown as it is and the check runs on it (R15-3): 17% reads "17%"; a press up
    /// goes to 20%, a press down to 15%. At 17% the Camry's range is 15.8 × 32 × 0.83 = 419.648, about 419 mi; with Libby skipped the 501.2 mi
    /// run out on the drive into Sandpoint (428.3 > 419), day 2.
    @Test func aStoredReserveOffTheStepsIsShownAndRuns() throws {
        let seventeen = TripCostFields(fuelReservePercent: 17)
        let up = try harness(fields: seventeen).settings()
        #expect(up.values.fuelRange?.reserve == 17 && up.values.fuelRange?.reserveText == "17%")
        up.stepFuelReserve(up: true)
        #expect(up.values.fuelRange?.reserveText == "20%")
        let down = try harness(fields: seventeen).settings()
        down.stepFuelReserve(up: false)
        #expect(down.values.fuelRange?.reserveText == "15%")
        #expect(FuelRangeRowValue.step(from: 17, up: true) == 20 && FuelRangeRowValue.step(from: 17, up: false) == 15)
        #expect(FuelRangeRowValue.step(from: 50, up: true) == nil && FuelRangeRowValue.step(from: 0, up: false) == nil)
        #expect(FuelRangeRowValue.step(from: 60, up: false) == 50 && FuelRangeRowValue.step(from: -5, up: true) == 0)
        let h = try harness(fields: seventeen) { stops, montana in stops[montana.stopIDs[2]]?.isSkipped = true }
        #expect(flags(h) == [[], [.noFuelStop(.measured(tenths: 5012), range: 419, unit: .miles, refill: .fuel)]])
    }

    /// 6.7: no tank size, no check; the row says what is missing and opens that vehicle. An electric vehicle needs its range and is told of a
    /// full charge, never a tank. No vehicle, no row.
    @Test func theRowSaysWhatTheVehicleLacks() throws {
        let tankless = try harness(tank: nil).settings()
        tankless.setFuelRangeCheck(true)
        let row = try #require(tankless.values.fuelRange)
        #expect(row.needs == "Needs the vehicle's tank size" && row.reserveText == nil && row.vehicleID == tankless.values.vehicleID)
        #expect(row.foot == "Assumes a full tank when the trip starts and at each Fuel stop.")

        let leaf = Vehicle(name: "Leaf", kind: .electric, fuelGrade: .electricity, kWhPer100Miles: 30)
        let electric = try CostsSettingsHarness { seed, montana in
            seed.vehicles = [GarageVehicle(vehicle: leaf, isDefault: true, createdAt: montana.typedAt, updatedAt: montana.typedAt)]
            seed.trips[montana.trip.id] = TripCostFields(fuelReservePercent: 15)
        }
        #expect(try electric.settings().values.fuelRange?.needs == "Needs the vehicle's range")
        var ranged = leaf
        ranged.rangeMiles = 272
        electric.store.saveVehicle(ranged, makeDefault: true, actionName: "Edit Vehicle", undoManager: nil)
        let charged = try #require(try electric.settings().values.fuelRange)
        #expect(charged.needs == nil && charged.reserveText == "15%")
        #expect(charged.foot == "Assumes a full charge when the trip starts and at each Charge stop.")

        let none = try CostsSettingsHarness { seed, _ in seed.vehicles = [] }
        #expect(try none.settings().values.fuelRange == nil)
    }

    /// R16-2: a stored reserve outside 0 to 50 (51, 60, −1: an import can bring one) is NOT SET. The one parse,
    /// `FuelRangeCheck.reserve(stored:)`, reads it as off for the row and the check alike: the switch reads off, no percent, no foot, no flag.
    /// The stored number stays until he changes it (Done with another change leaves it); turning the switch on sets 15% as always.
    @Test(arguments: [51, 60, -1]) func aStoredReserveOutside0To50IsNotSet(_ stored: Int) throws {
        let h = try harness(fields: TripCostFields(fuelReservePercent: stored)) { stops, montana in stops[montana.stopIDs[2]]?.isSkipped = true }
        let settings = try h.settings()
        let row = try #require(settings.values.fuelRange)
        #expect(!row.isOn && row.reserve == nil && row.reserveText == nil && row.foot == nil && row.needs == nil)
        #expect(flags(h) == [[], []], "the check is off, as the row reads")
        settings.setFuelRangeCheck(false)
        settings.stepFuelReserve(up: true)
        settings.setAvoidTolls(true)
        settings.done()
        #expect(h.store.tripCosts(h.tripID).fuelReservePercent == stored, "kept until he changes it")
        let again = try h.settings()
        again.setFuelRangeCheck(true)
        #expect(again.values.fuelRange?.reserveText == "15%")
        again.done()
        #expect(h.store.tripCosts(h.tripID).fuelReservePercent == 15)
        #expect(flags(h) == [[], [.noFuelStop(.measured(tenths: 5012), range: 429, unit: .miles, refill: .fuel)]])
    }

    /// R15-4: only the role that refills this trip's vehicle ends a stretch, and the warning names it. The Camry with Libby made a Charge stop:
    /// no refill, the 501.2 mi run out on day 2, "No fuel stop". The electric twin (272 mi × 0.85 = 231.2, about 231) with Libby a Fuel stop:
    /// a gas station does not recharge it, and 233.4 mi pass 231 on day 1, "No charging stop" for the 501.2 mi stretch; with Libby a Charge
    /// stop, the 323.0 mi stretch to it also passes 231 at 233.4 mi, on day 1, and Libby to Spokane's 178.2 mi
    /// fit. A plug-in hybrid counts Fuel stops on its gas figures (429): Libby Fuel, nothing; Libby Charge, 501.2 mi on day 2.
    @Test func onlyTheRoleThatRefillsThisVehicleEndsAStretch() throws {
        let onLibby: (StopRole) -> (inout [UUID: StopCostFields], MontanaCosts) -> Void = { role in { stops, montana in stops[montana.stopIDs[2]]?.role = role } }
        let fifteen = TripCostFields(fuelReservePercent: 15)
        #expect(flags(try harness(fields: fifteen, stops: onLibby(.charge)))
                == [[], [.noFuelStop(.measured(tenths: 5012), range: 429, unit: .miles, refill: .fuel)]])
        let leaf = Vehicle(name: "Leaf", kind: .electric, fuelGrade: .electricity, kWhPer100Miles: 30, rangeMiles: 272)
        let plugIn = Vehicle(name: "Plug-in", kind: .plugInHybrid, combinedMPG: 32, kWhPer100Miles: 30, rangeMiles: 42, tankGallons: 15.8)
        func with(_ vehicle: Vehicle, _ role: StopRole) throws -> [[DayPaneFlag]] {
            flags(try CostsSettingsHarness { seed, montana in
                seed.vehicles = [GarageVehicle(vehicle: vehicle, isDefault: true, createdAt: montana.typedAt, updatedAt: montana.typedAt)]
                seed.trips[montana.trip.id] = fifteen
                seed.stops[montana.stopIDs[2]]?.role = role
            })
        }
        #expect(try with(leaf, .fuel) == [[.noFuelStop(.measured(tenths: 5012), range: 231, unit: .miles, refill: .charge)], []])
        #expect(try with(leaf, .charge) == [[.noFuelStop(.measured(tenths: 3230), range: 231, unit: .miles, refill: .charge)], []])
        #expect(try with(plugIn, .fuel) == [[], []])
        #expect(try with(plugIn, .charge) == [[], [.noFuelStop(.measured(tenths: 5012), range: 429, unit: .miles, refill: .fuel)]])
    }

    /// A missing economy is not silent (R16-2): the Camry with its tank but saved with no highway figure, the trip on Highway, the
    /// check on. The row reads "Needs the vehicle's economy" in the Reserve's place and opens that vehicle, as the tank's does; the days say
    /// nothing while the check cannot run. Back on Combined, which the car has, the check runs: Reserve 15%, and day 2's warning. (Custom with
    /// no figure cannot be reached: Trip Settings and the cost model refuse Custom without one, and an emptied field returns to Combined.)
    @Test func aMissingEconomySaysWhatItNeeds() throws {
        let h = try CostsSettingsHarness { seed, montana in
            seed.vehicles[0].vehicle.tankGallons = 15.8
            seed.vehicles[0].vehicle.highwayMPG = nil
            seed.trips[montana.trip.id] = TripCostFields(fuelBasis: .highway, fuelReservePercent: 15)
            seed.stops[montana.stopIDs[2]]?.isSkipped = true
        }
        let settings = try h.settings()
        let row = try #require(settings.values.fuelRange)
        #expect(row.needs == "Needs the vehicle's economy" && row.reserveText == nil && row.vehicleID == settings.values.vehicleID)
        #expect(flags(h) == [[], []])
        settings.setBasis(.combined)
        #expect(settings.values.fuelRange?.needs == nil && settings.values.fuelRange?.reserveText == "15%")
        settings.done()
        #expect(flags(h) == [[], [.noFuelStop(.measured(tenths: 5012), range: 429, unit: .miles, refill: .fuel)]])
        #expect(CostsWords.needsEconomy == "Needs the vehicle's economy")
    }

    /// Done writes the three fields with the rest, as one step "Trip Settings", and Undo puts them back; Cancel writes nothing.
    @Test func doneWritesTheThreeFieldsAsOneStep() throws {
        let h = try harness()
        let settings = try h.settings()
        settings.setFuelRangeCheck(true)
        settings.stepFuelReserve(up: true)
        settings.setAvoidTolls(true)
        settings.setAvoidHighways(true)
        #expect(settings.values.avoidTolls && settings.values.avoidHighways && settings.hasChanges)
        settings.cancel()
        #expect(h.store.tripCosts(h.tripID) == .empty && !settings.values.avoidTolls && settings.values.fuelRange?.isOn == false)
        settings.setFuelRangeCheck(true)
        settings.setAvoidTolls(true)
        settings.done()
        let written = h.store.tripCosts(h.tripID)
        #expect(written.fuelReservePercent == 15 && written.avoidTolls && !written.avoidHighways)
        #expect(h.undo.undoActionName == "Trip Settings")
        h.undo.undo()
        #expect(h.store.tripCosts(h.tripID) == .empty)
        h.undo.redo()
        #expect(h.store.tripCosts(h.tripID).fuelReservePercent == 15)
    }

    /// The three fields as Trip Settings writes them, for the undo tests (the store's inverse restores only the fields its own
    /// write changed, so each field must be on its list, `CostsUndoFields.trip`).
    enum Field: CaseIterable, Sendable {
        case reserve, tolls, highways

        @MainActor func set(_ settings: TripSettingsModel) {
            switch self {
            case .reserve: settings.setFuelRangeCheck(true)
            case .tolls: settings.setAvoidTolls(true)
            case .highways: settings.setAvoidHighways(true)
            }
        }

        func isSet(_ fields: TripCostFields) -> Bool {
            switch self {
            case .reserve: fields.fuelReservePercent == 15
            case .tolls: fields.avoidTolls
            case .highways: fields.avoidHighways
            }
        }

        /// A different field, which another window changes meanwhile.
        var other: Field {
            switch self {
            case .reserve: .tolls
            case .tolls: .highways
            case .highways: .reserve
            }
        }
    }

    /// Each field, set with Done in the window's model, is undone and redone on that window's manager.
    @Test(arguments: Field.allCases) func eachFieldUndoesAndRedoes(_ field: Field) throws {
        let h = try harness()
        let settings = try h.settings()
        field.set(settings)
        settings.done()
        #expect(field.isSet(h.store.tripCosts(h.tripID)) && h.undo.undoActionName == "Trip Settings")
        h.undo.undo()
        #expect(h.store.tripCosts(h.tripID) == .empty)
        h.undo.redo()
        #expect(field.isSet(h.store.tripCosts(h.tripID)))
    }

    /// Two windows on one store: this window sets its field, another window then sets a different one; this window's Undo takes back its
    /// own field only, and the other window's keeps its value and its step stays on that window's stack.
    @Test(arguments: Field.allCases) func undoInOneWindowKeepsAnotherWindowsField(_ field: Field) throws {
        let h = try harness()
        let otherWindow = UndoManager()
        otherWindow.groupsByEvent = false
        let mine = try h.settings()
        let theirs = try #require(TripSettingsModel(tripID: h.tripID, library: h.library, store: h.store, costs: h.costs, now: h.clock,
                                                    timeZone: h.denver, locale: h.locale, undoManager: otherWindow))
        field.set(mine)
        mine.done()
        field.other.set(theirs)
        theirs.done()
        h.undo.undo()
        let fields = h.store.tripCosts(h.tripID)
        #expect(!field.isSet(fields) && field.other.isSet(fields))
        #expect(otherWindow.canUndo)
    }

    /// Done writes only what this sheet changed: a reserve set in another window while the sheet was open stays when the sheet changed only
    /// Avoid highways; a reserve the sheet changed is written over it.
    @Test func doneKeepsAReserveSetElsewhere() throws {
        let h = try harness()
        let settings = try h.settings()
        settings.setAvoidHighways(true)
        h.store.setTripCosts(TripCostFields(fuelReservePercent: 30), for: h.tripID, actionName: "Elsewhere", undoManager: nil)
        settings.done()
        #expect(h.store.tripCosts(h.tripID) == TripCostFields(fuelReservePercent: 30, avoidHighways: true))
        let again = try h.settings()
        again.setFuelRangeCheck(false)
        h.store.setTripCosts(TripCostFields(fuelReservePercent: 40, avoidHighways: true), for: h.tripID, actionName: "Elsewhere", undoManager: nil)
        again.done()
        #expect(h.store.tripCosts(h.tripID) == TripCostFields(avoidHighways: true), "the sheet turned it off, and that is written")
    }

    // MARK: The Day pane's warnings (6.7)

    /// With Libby as the Fuel stop the stretches are 323.0 and 178.2 mi: nothing at 15% (about 429); at 50% (about 252) the first runs out on
    /// the drive into Libby, day 2's.
    @Test func montanaWithLibbyAsItsFuelStop() throws {
        #expect(flags(try harness(fields: TripCostFields(fuelReservePercent: 15))) == [[], []])
        #expect(flags(try harness(fields: TripCostFields(fuelReservePercent: 50))) == [[], [.noFuelStop(.measured(tenths: 3230), range: 252, unit: .miles, refill: .fuel)]])
    }

    /// The model passes the core the Fuel stops by role and skip (`StopRole.of`, `isSkipped`): Libby skipped, or kept as a Sight stop, ends no
    /// stretch, and the 501.2 mi run out on the drive into Spokane. Sandpoint made the Fuel stop instead: 428.3 mi to it, within about 429.
    @Test func aSkippedFuelStopEndsNoStretch() throws {
        let fifteen = TripCostFields(fuelReservePercent: 15)
        let warning: [[DayPaneFlag]] = [[], [.noFuelStop(.measured(tenths: 5012), range: 429, unit: .miles, refill: .fuel)]]
        #expect(flags(try harness(fields: fifteen) { stops, montana in stops[montana.stopIDs[2]]?.isSkipped = true }) == warning)
        #expect(flags(try harness(fields: fifteen) { stops, montana in stops[montana.stopIDs[2]]?.role = .sight }) == warning)
        let sandpoint = try harness(fields: fifteen) { stops, montana in
            stops[montana.stopIDs[2]]?.isSkipped = true
            stops[montana.stopIDs[3]]?.role = .fuel
        }
        #expect(flags(sandpoint) == [[], []])
    }

    /// Nothing is checked with the check off, with no vehicle, or with a vehicle that has no tank size.
    @Test func offNoVehicleOrNoTankRaisesNothing() throws {
        let skipped: (inout [UUID: StopCostFields], MontanaCosts) -> Void = { stops, montana in stops[montana.stopIDs[2]]?.isSkipped = true }
        #expect(flags(try harness(stops: skipped)) == [[], []])
        #expect(flags(try harness(tank: nil, fields: TripCostFields(fuelReservePercent: 15), stops: skipped)) == [[], []])
        let none = try CostsSettingsHarness { seed, montana in
            seed.vehicles = []
            seed.trips[montana.trip.id] = TripCostFields(fuelReservePercent: 15)
            seed.stops[montana.stopIDs[2]]?.isSkipped = true
        }
        #expect(flags(none) == [[], []])
    }

    /// A drive still loading counts by its scaled straight line, as an estimate does, never silently (R16-2): with Sandpoint's
    /// drive loading, 323.0 mi + 74,309 m + 72.9 mi is at least 442.07, "442", passing about 429 on the drive into Spokane. When the route
    /// lands it is recomputed like any change: the measured 501.2 mi, nothing remembered.
    @Test func aLoadingDriveCountsByItsBoundUntilItLands() throws {
        let h = try harness(fields: TripCostFields(fuelReservePercent: 15)) { stops, montana in stops[montana.stopIDs[2]]?.isSkipped = true }
        var loading = h.montana.basis
        loading.pending = [h.sandpoint]
        h.costs.update(loading)
        #expect(flags(h) == [[], [.noFuelStop(.atLeast(whole: 442), range: 429, unit: .miles, refill: .fuel)]])
        h.costs.update(h.montana.basis)
        #expect(flags(h) == [[], [.noFuelStop(.measured(tenths: 5012), range: 429, unit: .miles, refill: .fuel)]])
    }

    /// A metric region: the stretch is the kilometer leaves' sum, 806.6 km, and the range about 691 km, rounded down once from 691.63.
    @Test func aMetricRegionWarnsInKilometers() throws {
        let h = try harness(locale: Locale(identifier: "en_CA"), fields: TripCostFields(fuelReservePercent: 15)) { stops, montana in
            stops[montana.stopIDs[2]]?.isSkipped = true
        }
        #expect(flags(h) == [[], [.noFuelStop(.measured(tenths: 8066), range: 691, unit: .kilometers, refill: .fuel)]])
    }

    /// Every drive an estimate (the harness's straight-line basis: no start place, so four drives, Logan Pass to Whitefish on day 1, the rest
    /// on day 2), Libby the Fuel stop. Each straight line is rounded down to a metre and scaled to 994/1000 (55,207, 89,441, 74,309 and 93,991
    /// m), so the stretches are at least 144,648 m = 89.88 mi, "89", and 168,300 m = 104.58 mi, "104". At 15% (about 429) neither settles it:
    /// both days' Drives estimated note says "fuel range not checked". With a 3.0 gal tank and no reserve (about 96 mi) the second warns "at
    /// least 104 mi" on the drive into Spokane, and day 2 still carries the first stretch's note. Off, nothing: the costs' own plain "Drives
    /// estimated" stands.
    @Test func estimatedDrivesAreJudgedOnTheirLowerBound() throws {
        let estimated = { (h: CostsSettingsHarness) in
            h.costs.update(CostsSettingsHarness.estimatedBasis(h.montana.trip, names: h.montana.stopNames))
        }
        let notChecked = try harness(fields: TripCostFields(fuelReservePercent: 15))
        estimated(notChecked)
        #expect(flags(notChecked) == [[.drivesEstimated(fuelRangeNotChecked: true)], [.drivesEstimated(fuelRangeNotChecked: true)]])
        #expect(notChecked.costs.days.map(\.drivesEstimated) == [true, true])
        let small = try harness(tank: 3.0, fields: TripCostFields(fuelReservePercent: 0))
        estimated(small)
        #expect(flags(small) == [[.drivesEstimated(fuelRangeNotChecked: true)],
                                 [.noFuelStop(.atLeast(whole: 104), range: 96, unit: .miles, refill: .fuel), .drivesEstimated(fuelRangeNotChecked: true)]])
        let off = try harness()
        estimated(off)
        #expect(flags(off) == [[], []] && off.costs.days.map(\.drivesEstimated) == [true, true])
    }

    /// The Rims trip through the model's mapping and the one composition of a flag's words (`DayPaneFlag.shown`, `spoken`), each day saying
    /// only what is true of it (R16-2). North Rim to the South Rim unrouted on day 1 (a straight line of 17,679 m, scaled), then
    /// 300.0 and 250.0 mi measured, the Camry's 15.8 gal at 0% (about 505 mi): at least 560.98 mi, passing the range on day 3's drive. Day 1
    /// holds the estimate itself; day 2's own drive is measured but lies in the same unvouched stretch; day 3 carries the warning.
    @Test func eachDayOfAnUnvouchedStretchSaysWhatIsTrueOfIt() {
        let points = [(36.1979, -112.0526, 0), (36.0544, -112.1401, 0), (35.1983, -111.6513, 1), (35.0844, -106.6504, 2)]
        let places = points.indices.map { index in
            Place(name: "Stop \(index)", coordinate: Coordinate(latitude: points[index].0, longitude: points[index].1),
                  timeZoneIdentifier: "America/Phoenix", category: .landscape, origin: .user)
        }
        let stops = points.indices.map { Stop(place: places[$0], dayIndex: points[$0].2, session: .goldenMorning, kind: .waypoint) }
        let trip = Trip(name: "Rims", startDay: LocalDay(year: 2027, month: 6, day: 12), dayCount: 3, stops: stops, startPlaceID: nil)
        var legs: [LegKey: Leg] = [:]
        for (index, meters) in [1: 482_803.2, 2: 402_336.0] {
            legs[LegKey(stops[index].id, stops[index + 1].id)] = Leg(from: places[index].coordinate, to: places[index + 1].coordinate,
                                                                     seconds: meters / 25, meters: meters, isEstimate: false)
        }
        let layout = TripDayLayout.make(trip: trip, start: nil, schedule: Scheduler().schedule(trip: trip, start: nil, windows: [:], legs: legs),
                                        lights: [:], suggestions: [])
        let camry = Vehicle(name: "Camry", kind: .gas, cityMPG: 28, highwayMPG: 39, combinedMPG: 32, tankGallons: 15.8)
        let inputs = TripCostInputs(layout: layout, trip: trip, vehicle: camry,
                                    legStates: Array(repeating: nil, count: TripCostInputs.drives(layout).count), now: CostsPreviewData.montanaNow)
        let check = inputs.fuelRange(reservePercent: 0, fuelStops: [], unit: .miles)
        let days = (0..<3).map { TripCostsFrame.fuelRangeFlags(check, inputs: inputs, onDay: $0) }
        #expect(days == [[.drivesEstimated(fuelRangeNotChecked: true)], [.fuelRangeNotChecked],
                         [.noFuelStop(.atLeast(whole: 560), range: 505, unit: .miles, refill: .fuel)]])
        let english = Locale(identifier: "en_US")
        let shown = days.map { $0.map { $0.shown(instant: { _, _ in "" }, wallTime: { _ in "" }, locale: english).title } }
        #expect(shown == [["Drives estimated · fuel range not checked"], ["Fuel range not checked · an earlier drive is estimated"],
                          ["No fuel stop for at least 560 mi · range about 505 mi"]])
        let spoken = days.map { $0.map { $0.spoken(instant: { _, _ in "" }, wallTime: { _ in "" }) } }
        #expect(spoken == [["Drives estimated, fuel range not checked"], ["Fuel range not checked, an earlier drive is estimated"],
                           ["No fuel stop for at least 560 miles, range about 505 miles"]])
    }

    /// The check turned on in Trip Settings reaches the Day panes with Done, in the same turn. It is a flag only: every other figure of every
    /// day, and the trip's stops, are as they were.
    @Test func theWarningArrivesWithDoneAndMovesNothing() throws {
        let h = try harness { stops, montana in stops[montana.stopIDs[2]]?.isSkipped = true }
        let before = h.costs.days, stops = h.library.trips.value(id: h.tripID)?.stops
        let settings = try h.settings()
        settings.setFuelRangeCheck(true)
        settings.done()
        let after = h.costs.days
        #expect(after.map(\.fuelRangeFlags) == [[], [.noFuelStop(.measured(tenths: 5012), range: 429, unit: .miles, refill: .fuel)]])
        var unflagged = after
        for index in unflagged.indices { unflagged[index].fuelRangeFlags = [] }
        #expect(unflagged == before)
        #expect(h.library.trips.value(id: h.tripID)?.stops == stops)
    }

    @Test func theWords() {
        let english = Locale(identifier: "en_US")
        #expect(CostsWords.reserve(15, locale: english) == "15%" && CostsWords.reserve(0, locale: english) == "0%")
        #expect(CostsWords.fuelRangeCheckRow == "Fuel range check" && CostsWords.reserveRow == "Reserve")
        #expect(CostsWords.routeSection == "Route" && CostsWords.avoidTollsRow == "Avoid tolls" && CostsWords.avoidHighwaysRow == "Avoid highways")
        #expect(CostsWords.routeFoot == "Applies to the drives Iter plans. Apple Maps may choose its own route when you hand a drive to it.")
        #expect(CostsWords.fullTankAssumption == "Assumes a full tank when the trip starts and at each Fuel stop.")
        #expect(CostsWords.fullChargeAssumption == "Assumes a full charge when the trip starts and at each Charge stop.")
        #expect(CostsWords.needsTankSize == "Needs the vehicle's tank size" && CostsWords.needsRange == "Needs the vehicle's range")
    }

    /// KNOWN LIMIT, pinned so whoever changes it sees it. A drive that already has a route and is being fetched again counts for the check
    /// by its lower bound, as an estimate does (R16-2), but the costs do not call it estimated: loading and estimated stay apart for them
    /// (principle 11, 2.5 States). Libby is the Fuel stop and Sandpoint's drive reloads: Libby to Spokane is at least 74,309 m + 72.9 mi =
    /// 119.07, "119", within about 429, so day 2 is not vouched for, and with nothing earlier estimated it reads "Fuel range not checked · an
    /// earlier drive is estimated" for those seconds, which is not true of that day. Day 1's 323.0 mi to Libby are measured and say nothing.
    @Test func knownLimitARouteFetchedAgainReadsAsAnEarlierEstimate() throws {
        let h = try harness(fields: TripCostFields(fuelReservePercent: 15))
        var loading = h.montana.basis
        loading.pending = [h.sandpoint]
        h.costs.update(loading)
        let days = h.costs.days
        #expect(days.map(\.fuelRangeFlags) == [[], [.drivesEstimated(fuelRangeNotChecked: true)]])
        #expect(days.map(\.drivesEstimated) == [false, false], "the costs see no estimate")
        let day2 = DayPaneFlag.forDay(h.montana.schedule[1], days[1], fuelRange: days[1].fuelRangeFlags)
        #expect(day2 == [.fuelRangeNotChecked])
        #expect(day2.map { $0.shown(instant: { _, _ in "" }, wallTime: { _ in "" }, locale: Locale(identifier: "en_US")).title }
                == ["Fuel range not checked · an earlier drive is estimated"])
    }
}
