import Foundation
import Testing
import IterCosts
@testable import IterFeatures

/// The vehicle form (DESIGN 2.14): what it takes and refuses, "EPA 32" and Reset derived from the year and `epaID`, the
/// kinds and their grades, the default vehicle, and saving through the seam with its undo name. EPA figures are the bundled dataset's.
@MainActor
@Suite struct CostsVehicleFormTests {
    typealias Field = VehicleFormModel.Field

    let clock = CostsTestClock()
    let undo = UndoManager()
    let en = Locale(identifier: "en_US")
    let catalog = EPACatalog()

    init() {
        undo.groupsByEvent = false
    }

    /// Every write must be inside `act`: there is no run loop here to open and close the undo groups.
    func makeStore() -> InMemoryCostsStore {
        let clock = self.clock
        return InMemoryCostsStore(now: { clock() })
    }

    func act(_ body: () -> Void) {
        undo.beginUndoGrouping()
        body()
        undo.endUndoGrouping()
    }

    func entry(_ year: Int, _ id: Int) async throws -> EPAEntry {
        let found = try await catalog.entry(year: year, epaID: id)
        return try #require(found)
    }

    func manual(_ store: InMemoryCostsStore) -> VehicleFormModel {
        VehicleFormModel(store: store, catalog: nil, locale: en, undoManager: undo)
    }

    /// A gas vehicle added to the Garage as a step of its own, as another window would.
    func add(_ name: String, _ combined: Double, to store: InMemoryCostsStore, makeDefault: Bool = false) {
        let vehicle = Vehicle(name: name, kind: .gas, combinedMPG: combined)
        act { store.saveVehicle(vehicle, makeDefault: makeDefault, actionName: CostsWords.addVehicle) }
    }

    @Test func manualNameAndCombinedSaves() throws {
        let store = makeStore()
        let form = manual(store)
        #expect(!form.canSave)
        form.name = "Van"
        #expect(!form.canSave, "a name alone is not enough")
        form.combined = "18"
        #expect(form.canSave && form.confirmTitle == "Add" && form.title == "Vehicle" && !form.isEditing)
        #expect(form.economyFooter == nil, "a vehicle entered by hand has no EPA data to speak of")
        var saved = false
        act { saved = form.save() }
        #expect(saved && undo.undoActionName == "Add Vehicle")
        let van = try #require(store.vehicles.first)
        #expect(store.vehicles.count == 1 && van.isDefault)
        #expect(van.vehicle.name == "Van" && van.vehicle.kind == .gas && van.vehicle.fuelGrade == .regular && van.vehicle.combinedMPG == 18)
        #expect(van.vehicle.cityMPG == nil && van.vehicle.highwayMPG == nil && van.vehicle.epaID == nil && van.vehicle.tankGallons == nil)
        // A trip with no vehicle of its own is costed on it: Montana's fourth leg, 169,464 m, is 105.3 mi; at 18 mpg 5.9 gal (58.5, half
        // up); at $3.098, $18.28.
        let car = try #require(store.costingVehicle(forTrip: UUID()))
        let leg = TripCosts.compute(legs: [CostLeg(dayIndex: 0, distanceMeters: 169_464)], lodging: [], vehicle: car,
                                    fuel: FuelSettings(gasPriceMilli: 3098)).legs[0]
        #expect(leg.tenthsOfMiles == 1053 && leg.energyTenths == 59 && leg.fuelCents == 1828)
    }

    @Test func epaHintAndReset() async throws {
        // 2023 Toyota Camry LE/SE (45724): 28 city, 39 highway, 32 combined.
        let form = VehicleFormModel(store: makeStore(), catalog: catalog, from: try await entry(2023, 45724), locale: en, undoManager: undo)
        form.combined = "30"
        #expect(form.epaHint(for: .combined) == "EPA 32")
        #expect(form.epaHint(for: .city) == nil && form.epaHint(for: .highway) == nil && form.epaHint(for: .tankGallons) == nil)
        #expect(form.canSave, "an overridden figure is his to keep")
        form.reset(.combined)
        #expect(form.combined == "32" && form.epaHint(for: .combined) == nil)
        form.city = "27.5"
        #expect(form.epaHint(for: .city) == "EPA 28", "a figure it cannot take differs from the EPA's too")
        #expect(form.message(for: .city) == "Enter mpg from 1 to 200" && !form.canSave)
        form.reset(.city)
        #expect(form.city == "28" && form.canSave)
    }

    @Test func theHintIsDerivedFromTheEPAIDWhenEditing() async throws {
        let store = makeStore()
        let picked = VehicleFormModel(store: store, catalog: catalog, from: try await entry(2023, 45724), locale: en, undoManager: undo)
        picked.combined = "30"
        act { _ = picked.save() }
        let stored = try #require(store.vehicles.first?.vehicle)
        #expect(stored.combinedMPG == 30 && stored.epaID == 45724, "the override is stored as a figure; nothing says it was one")
        let form = VehicleFormModel(store: store, catalog: catalog, editing: stored, locale: en, undoManager: undo)
        #expect(picked.economyFooter == "From the EPA data. A figure you change shows Reset.")
        #expect(form.isEditing && form.confirmTitle == "Save" && form.title == "Vehicle" && form.combined == "30")
        #expect(form.epaHint(for: .combined) == nil && form.economyFooter == nil, "not before the row is looked up")
        await form.open()
        #expect(form.epaHint(for: .combined) == "EPA 32" && form.economyFooter == "From the EPA data. A figure you change shows Reset.")
        form.reset(.combined)
        act { _ = form.save() }
        #expect(undo.undoActionName == "Edit Vehicle")
        #expect(store.vehicles.count == 1 && store.vehicles[0].vehicle.combinedMPG == 32 && store.vehicles[0].vehicle.id == stored.id)
    }

    @Test func aVehicleFindsItsRowByYearAndIDAlone() async throws {
        // Its names play no part: 45724 is the 2023 Camry LE/SE (28/39/32) whatever the vehicle calls its make and model, or with none.
        let renamed = Vehicle(name: "Mine", year: 2023, make: "Nope", model: "Nope", kind: .gas, cityMPG: 28, highwayMPG: 39,
                              combinedMPG: 30, epaID: 45724)
        let unnamed = Vehicle(name: "Mine", year: 2023, kind: .gas, cityMPG: 28, highwayMPG: 39, combinedMPG: 30, epaID: 45724)
        for vehicle in [renamed, unnamed] {
            let form = VehicleFormModel(store: makeStore(), catalog: catalog, editing: vehicle, locale: en, undoManager: undo)
            await form.open()
            #expect(form.epaHint(for: .combined) == "EPA 32" && form.epaHint(for: .city) == nil, "\(vehicle.make ?? "no make")")
        }
        // The right names in another year, or with no year: nothing is looked for by name, so there is no hint.
        let otherYear = Vehicle(name: "Camry", year: 2022, make: "Toyota", model: "Camry LE/SE", kind: .gas, combinedMPG: 30, epaID: 45724)
        let noYear = Vehicle(name: "Camry", make: "Toyota", model: "Camry LE/SE", kind: .gas, combinedMPG: 30, epaID: 45724)
        for vehicle in [otherYear, noYear] {
            let form = VehicleFormModel(store: makeStore(), catalog: catalog, editing: vehicle, locale: en, undoManager: undo)
            await form.open()
            #expect(form.epaHint(for: .combined) == nil, "\(vehicle.year.map { String($0) } ?? "no year")")
        }
        // The Montana sample, overridden.
        var sample = try #require(CostsPreviewData.montana().seed.vehicles.first?.vehicle)
        sample.combinedMPG = 30
        let form = VehicleFormModel(store: makeStore(), catalog: catalog, editing: sample, locale: en, undoManager: undo)
        await form.open()
        #expect(form.epaHint(for: .combined) == "EPA 32" && form.epaHint(for: .city) == nil)
    }

    @Test func everyFieldTakesOnlyTheFiguresItShows() {
        let mpg = "Enter mpg from 1 to 200", kWh = "Enter kWh/100 mi from 1.0 to 200.0"
        let range = "Enter a range from 1 to 1,000 mi", tank = "Enter a tank size from 1.0 to 200.0 gal"
        let cases: [(Field, String, String?)] = [
            (.combined, "1", nil), (.combined, "200", nil), (.combined, " 32 ", nil), (.combined, "0", mpg), (.combined, "201", mpg),
            (.combined, "27.5", mpg), (.combined, "32.0", mpg), (.combined, "abc", mpg), (.combined, "-5", mpg), (.combined, "$32", mpg),
            (.city, "", nil), (.city, "1", nil), (.city, "201", mpg), (.highway, "200", nil), (.highway, "0", mpg),
            (.kWhPer100Miles, "1", nil), (.kWhPer100Miles, "1.0", nil), (.kWhPer100Miles, "200.0", nil), (.kWhPer100Miles, "0.9", kWh),
            (.kWhPer100Miles, "200.1", kWh), (.kWhPer100Miles, "25.55", kWh),
            (.rangeMiles, "", nil), (.rangeMiles, "1", nil), (.rangeMiles, "1000", nil), (.rangeMiles, "1,000", nil), (.rangeMiles, "0", range),
            (.rangeMiles, "1001", range), (.rangeMiles, "272.5", range), (.rangeMiles, "1,00", range),
            (.tankGallons, "", nil), (.tankGallons, "1.0", nil), (.tankGallons, "200.0", nil), (.tankGallons, "13.2", nil),
            (.tankGallons, "0.9", tank), (.tankGallons, "200.1", tank), (.tankGallons, "13.25", tank),
        ]
        for (field, typed, refusal) in cases {
            let form = manual(makeStore())
            form.name = "Test"
            if field == .kWhPer100Miles || field == .rangeMiles {
                form.kind = .electric
                if field == .rangeMiles { form.kWhPer100Miles = "25.5" }
            } else if field != .combined {
                form.combined = "32"
            }
            switch field {
            case .city: form.city = typed
            case .highway: form.highway = typed
            case .combined: form.combined = typed
            case .kWhPer100Miles: form.kWhPer100Miles = typed
            case .rangeMiles: form.rangeMiles = typed
            case .tankGallons: form.tankGallons = typed
            }
            #expect(form.message(for: field) == refusal, "\(field) \"\(typed)\"")
            #expect(form.canSave == (refusal == nil), "\(field) \"\(typed)\"")
        }
    }

    @Test func eachFieldIsSpokenWithItsUnitAndAnEmptyOneSaysNoneEntered() {
        let form = manual(makeStore())
        let empty = Field.allCases.map { form.spokenValue(for: $0) }
        #expect(empty == ["none entered, miles per gallon", "none entered, miles per gallon", "none entered, miles per gallon",
                          "none entered, kilowatt hours per 100 miles", "none entered, miles", "none entered, gallons"])
        form.city = "28"
        form.tankGallons = " 13.2 "
        form.kWhPer100Miles = "25.5"
        form.rangeMiles = "272"
        let filled = Field.allCases.map { form.spokenValue(for: $0) }
        #expect(filled == ["28 miles per gallon", "none entered, miles per gallon", "none entered, miles per gallon",
                           "25.5 kilowatt hours per 100 miles", "272 miles", "13.2 gallons"])
    }

    @Test func aRefusedFigureIsNeitherSavedNorChanged() {
        let store = makeStore()
        let form = manual(store)
        form.name = "Van"
        form.combined = "201"
        var saved = true
        act { saved = form.save() }
        #expect(!saved && store.vehicles.isEmpty && form.combined == "201", "never clamped to 200, never saved")
    }

    @Test func aStoredFigureIsShownExactly() {
        // Written outside this form (an import), a figure finer than its field opens as it is and is refused, never rounded to fit.
        let foreign = Vehicle(name: "Imported", kind: .gas, combinedMPG: 32.004, tankGallons: 13.25)
        let form = VehicleFormModel(store: makeStore(), catalog: nil, editing: foreign, locale: en, undoManager: undo)
        #expect(form.combined == "32.004" && form.tankGallons == "13.25")
        #expect(form.message(for: .combined) == "Enter mpg from 1 to 200" && form.message(for: .tankGallons) == "Enter a tank size from 1.0 to 200.0 gal")
        #expect(!form.canSave)
        let electric = Vehicle(name: "EV", kind: .electric, fuelGrade: .electricity, kWhPer100Miles: 25.4929)
        #expect(VehicleFormModel(store: makeStore(), catalog: nil, editing: electric, locale: en, undoManager: undo).kWhPer100Miles == "25.4929")
    }

    @Test func kWhIsStoredAsShown() throws {
        let store = makeStore()
        let leaf = manual(store)
        leaf.name = "Leaf"
        leaf.kind = .electric
        leaf.kWhPer100Miles = "25.55"
        #expect(!leaf.canSave && leaf.message(for: .kWhPer100Miles) == "Enter kWh/100 mi from 1.0 to 200.0", "25.55 would show as 25.6")
        leaf.kWhPer100Miles = "25.5"
        act { _ = leaf.save() }
        let ev = manual(store)
        ev.name = "EV"
        ev.kind = .electric
        ev.kWhPer100Miles = "25"
        act { _ = ev.save() }
        let figures = store.vehicles.map { $0.vehicle.kWhPer100Miles }
        #expect(figures == [25.5, 25.0])
        let details = store.vehicles.map { GarageModel.row($0, locale: en).detail }
        #expect(details == ["25.5 kWh/100 mi", "25.0 kWh/100 mi"])
    }

    @Test func anElectricVehicleNeverShowsMPGe() async throws {
        // 2022 Tesla Model 3 RWD (45013): 25.5 kWh/100 mi (25.4929 in the dataset), 272 mi; its 138/126/132 are MPGe.
        let form = VehicleFormModel(store: makeStore(), catalog: catalog, from: try await entry(2022, 45013), locale: en, undoManager: undo)
        #expect(form.kind == .electric && form.fuelGrade == .electricity && form.gradeOptions.isEmpty)
        #expect(!form.shows(.city) && !form.shows(.highway) && !form.shows(.combined))
        #expect(form.kWhPer100Miles == "25.5" && form.rangeMiles == "272" && form.canSave)
        form.kind = .gas
        let mpg: [String] = [form.city, form.highway, form.combined]
        #expect(mpg == ["", "", ""] && form.epaHint(for: .combined) == nil, "no MPGe as a figure or as a hint")
        #expect(form.fuelGrade == .regular && !form.canSave)
    }

    @Test func eachKindSetsAGradeItCanBeCostedAt() {
        let form = manual(makeStore())
        #expect(form.gradeOptions == [.regular, .midgrade, .premium])
        form.kind = .diesel
        #expect(form.fuelGrade == .diesel && form.gradeOptions == [.diesel], "Gas to Diesel")
        form.kind = .gas
        #expect(form.fuelGrade == .regular, "Diesel to Gas")
        form.fuelGrade = .premium
        form.kind = .hybrid
        #expect(form.fuelGrade == .premium, "a gasoline grade stays with a gasoline kind")
        form.kind = .plugInHybrid
        #expect(form.fuelGrade == .premium && form.gradeOptions == [.regular, .midgrade, .premium])
        form.kind = .electric
        #expect(form.fuelGrade == .electricity && form.gradeOptions.isEmpty, "Plug-in Hybrid to Electric")
        form.kind = .diesel
        #expect(form.fuelGrade == .diesel, "Electric to Diesel")
        form.kind = .hybrid
        #expect(form.fuelGrade == .regular, "Diesel to Hybrid")
        form.kind = .electric
        form.kind = .gas
        #expect(form.fuelGrade == .regular, "Electric to Gas")
        form.kind = .diesel
        form.kind = .electric
        #expect(form.fuelGrade == .electricity, "Diesel to Electric")
        #expect(form.shows(.tankGallons) && !form.shows(.combined))
    }

    @Test func aGasCarCannotBeSavedOnDiesel() throws {
        let store = makeStore()
        let form = manual(store)
        form.name = "Van"
        form.combined = "18"
        form.fuelGrade = .diesel
        var saved = true
        act { saved = form.save() }
        #expect(!saved && !form.canSave && store.vehicles.isEmpty, "Gas on Diesel would be priced at the diesel average")
        form.kind = .diesel
        act { saved = form.save() }
        let van = try #require(store.vehicles.first?.vehicle)
        #expect(saved && van.kind == .diesel && van.fuelGrade == .diesel)
        // A vehicle stored on a grade its kind does not offer opens on it, offered, and saves unchanged: nothing changes silently.
        let old = Vehicle(name: "Old", kind: .gas, fuelGrade: .diesel, combinedMPG: 20)
        act { store.saveVehicle(old, makeDefault: false, actionName: CostsWords.addVehicle) }
        let edit = VehicleFormModel(store: store, catalog: nil, editing: old, locale: en, undoManager: undo)
        #expect(edit.gradeOptions == [.regular, .midgrade, .premium, .diesel] && edit.fuelGrade == .diesel && edit.vehicle == old)
    }

    @Test func aPlugInHybridKeepsItsElectricFiguresAcrossKinds() async throws {
        // 2023 Toyota Prius Prime SE (47229): 53/51/52 on regular, 26 kWh/100 mi, 45 mi on the battery.
        let form = VehicleFormModel(store: makeStore(), catalog: catalog, from: try await entry(2023, 47229), locale: en, undoManager: undo)
        #expect(form.kind == .plugInHybrid && form.combined == "52")
        #expect(form.shows(.kWhPer100Miles) && form.kWhPer100Miles == "26.0" && form.rangeMiles == "45")
        #expect(!form.isEditable(.kWhPer100Miles) && !form.isEditable(.rangeMiles), "information only: it is costed on gas")
        form.kind = .gas
        #expect(!form.shows(.kWhPer100Miles) && !form.shows(.rangeMiles))
        #expect(form.vehicle != nil && form.vehicle?.kWhPer100Miles == nil, "a gas vehicle saves no electric figure")
        form.kind = .plugInHybrid
        #expect(form.shows(.kWhPer100Miles) && form.kWhPer100Miles == "26.0" && form.rangeMiles == "45")
        let saved = try #require(form.vehicle)
        #expect(saved.combinedMPG == 52 && saved.kWhPer100Miles == 26 && saved.rangeMiles == 45)
        // Typed as Electric, a figure that differs shows "EPA 26.0" with Reset; read-only on the plug-in hybrid, neither.
        form.kind = .electric
        form.kWhPer100Miles = "30"
        #expect(form.epaHint(for: .kWhPer100Miles) == "EPA 26.0")
        form.kind = .plugInHybrid
        #expect(form.epaHint(for: .kWhPer100Miles) == nil)
        form.reset(.kWhPer100Miles)
        #expect(form.kWhPer100Miles == "30", "Reset does nothing on a read-only field")
        // One it cannot take is hidden on the plug-in hybrid, blocks nothing and is not saved; as Electric it says why again.
        form.kind = .electric
        form.kWhPer100Miles = "25.55"
        #expect(form.message(for: .kWhPer100Miles) != nil)
        form.kind = .plugInHybrid
        #expect(!form.shows(.kWhPer100Miles) && form.message(for: .kWhPer100Miles) == nil && form.canSave)
        #expect(form.vehicle?.kWhPer100Miles == nil && form.vehicle?.rangeMiles == 45)
        // One entered by hand has none, shows none, and is never asked for them.
        let byHand = manual(makeStore())
        byHand.name = "PHEV"
        byHand.kind = .plugInHybrid
        byHand.combined = "40"
        #expect(!byHand.shows(.kWhPer100Miles) && !byHand.shows(.rangeMiles) && byHand.canSave)
        #expect(byHand.vehicle?.kWhPer100Miles == nil && byHand.vehicle?.rangeMiles == nil)
    }

    @Test func aPlugInHybridSaysItIsCostedOnGas() async throws {
        // 2023 Toyota Prius Prime SE (47229), picked; a plug-in hybrid entered by hand, with no electric figures; a gas car; an electric one.
        let picked = VehicleFormModel(store: makeStore(), catalog: catalog, from: try await entry(2023, 47229), locale: en, undoManager: undo)
        #expect(picked.phevNote == "Costed on gas only.")
        let byHand = manual(makeStore())
        #expect(byHand.phevNote == nil, "a new form is Gas")
        byHand.kind = .plugInHybrid
        #expect(byHand.phevNote == "Costed on gas only." && !byHand.shows(.kWhPer100Miles))
        let camry = VehicleFormModel(store: makeStore(), catalog: catalog, from: try await entry(2023, 45724), locale: en, undoManager: undo)
        #expect(camry.phevNote == nil)
        picked.kind = .electric
        #expect(picked.phevNote == nil, "it follows the kind")
    }

    @Test func hasChangesFollowsWhatWasTypedAndClearsOnSave() async throws {
        // A picked Camry LE/SE (45724) into an empty Garage: it opens unchanged, as the first vehicle and so the default.
        let store = makeStore()
        let form = VehicleFormModel(store: store, catalog: catalog, from: try await entry(2023, 45724), locale: en, undoManager: undo)
        #expect(!form.hasChanges)
        form.combined = "30"
        #expect(form.hasChanges)
        form.combined = "32"
        #expect(!form.hasChanges, "a change put back is no change")
        form.fuelGrade = .premium
        #expect(form.hasChanges, "the grade")
        form.fuelGrade = .regular
        form.kind = .hybrid
        #expect(form.hasChanges, "the kind")
        form.kind = .gas
        form.isDefault = false
        #expect(form.isDefault && !form.hasChanges, "the first vehicle's switch is locked on: a write to it is no change")
        form.name = "Daily"
        act { _ = form.save() }
        #expect(!form.hasChanges, "after Save")
        let edit = VehicleFormModel(store: store, catalog: nil, editing: try #require(store.vehicles.first?.vehicle), locale: en, undoManager: undo)
        #expect(!edit.hasChanges, "an edit opens on the stored vehicle")
        edit.tankGallons = "13.2"
        #expect(edit.hasChanges)
        // An empty form: anything typed, or a kind and grade changed from Gas and Regular.
        let empty = manual(store)
        #expect(!empty.hasChanges)
        empty.isDefault = true
        #expect(empty.hasChanges, "the switch")
        empty.isDefault = false
        #expect(!empty.hasChanges, "switched back")
        empty.name = "V"
        #expect(empty.hasChanges)
        empty.name = ""
        empty.kind = .electric
        #expect(empty.hasChanges)
    }

    @Test func vehicleIDIsTheIDSaveWritesUnder() async throws {
        let store = makeStore()
        let form = manual(store)
        let id = form.vehicleID
        form.name = "Van"
        form.combined = "18"
        act { _ = form.save() }
        #expect(store.vehicles.first?.vehicle.id == id && form.vehicleID == id)
        let picked = VehicleFormModel(store: store, catalog: catalog, from: try await entry(2023, 45724), locale: en, undoManager: undo)
        let pickedID = picked.vehicleID
        #expect(pickedID != id && picked.vehicleID == pickedID, "fixed when the form is made")
        act { _ = picked.save() }
        #expect(store.vehicles.last?.vehicle.id == pickedID)
        let edit = VehicleFormModel(store: store, catalog: nil, editing: store.vehicles[0].vehicle, locale: en, undoManager: undo)
        #expect(edit.vehicleID == id)
    }

    @Test func defaultVehicleRules() throws {
        let store = makeStore()
        let first = manual(store)
        #expect(first.isDefault && first.isDefaultLocked, "the first vehicle is the default")
        first.name = "Camry"
        first.combined = "32"
        act { _ = first.save() }
        #expect(first.isDefaultLocked, "and stays so while it is the default")
        let second = manual(store)
        #expect(!second.isDefault && !second.isDefaultLocked)
        second.name = "Van"
        second.combined = "18"
        second.isDefault = true
        act { _ = second.save() }
        let defaults = store.vehicles.map { $0.isDefault }
        #expect(defaults == [false, true])
        #expect(second.isDefaultLocked && !first.isDefaultLocked, "the lock follows the default")
        let editingDefault = VehicleFormModel(store: store, catalog: nil, editing: store.vehicles[1].vehicle, locale: en, undoManager: undo)
        #expect(editingDefault.isEditing && editingDefault.isDefault && editingDefault.isDefaultLocked)
        let editingOther = VehicleFormModel(store: store, catalog: nil, editing: store.vehicles[0].vehicle, locale: en, undoManager: undo)
        #expect(!editingOther.isDefault && !editingOther.isDefaultLocked)
        editingOther.isDefault = true
        act { _ = editingOther.save() }
        let moved = store.vehicles.map { $0.isDefault }
        #expect(moved == [true, false] && undo.undoActionName == "Edit Vehicle")
    }

    @Test func aSecondSaveIsAnEditAndAnUnchangedSaveWritesNothing() {
        let store = makeStore()
        let form = manual(store)
        form.name = "Van"
        form.combined = "18"
        act { _ = form.save() }
        #expect(form.isEditing && form.confirmTitle == "Save")
        let revision = store.revision
        var saved = false
        act { saved = form.save() }
        #expect(saved && store.revision == revision, "nothing changed: nothing written, no empty undo step")
        form.combined = "19"
        act { _ = form.save() }
        #expect(store.revision == revision + 1 && undo.undoActionName == "Edit Vehicle")
        #expect(store.vehicles.count == 1 && store.vehicles[0].vehicle.combinedMPG == 19)
    }

    /// A form opened on the Van, then another window renames it to Camper; A sets the tank and saves. Only what A changed is written,
    /// onto the vehicle as it stands, so the rename stays.
    @Test func aSaveWritesOnlyWhatItsFormChangedOntoTheVehicleAsItStands() throws {
        let store = makeStore()
        add("Van", 18, to: store)
        let van = try #require(store.vehicles.first?.vehicle)
        let a = VehicleFormModel(store: store, catalog: nil, editing: van, locale: en, undoManager: undo)
        let b = VehicleFormModel(store: store, catalog: nil, editing: van, locale: en, undoManager: undo)
        b.name = "Camper"
        act { _ = b.save() }
        a.tankGallons = "13.2"
        act { _ = a.save() }
        let saved = try #require(store.vehicles.first?.vehicle)
        #expect(store.vehicles.count == 1 && saved.name == "Camper" && saved.tankGallons == 13.2 && saved.combinedMPG == 18)
    }

    /// A's form on the Camry, the default; another window makes the Van the default; A sets the tank and saves without touching the
    /// switch. The default stays where the other window put it.
    @Test func aSaveWritesTheDefaultOnlyIfHeSwitchedIt() {
        let store = makeStore()
        add("Camry", 32, to: store)
        add("Van", 18, to: store)
        let a = VehicleFormModel(store: store, catalog: nil, editing: store.vehicles[0].vehicle, locale: en, undoManager: undo)
        #expect(a.isDefault && a.isDefaultLocked)
        act { store.saveVehicle(store.vehicles[1].vehicle, makeDefault: true, actionName: CostsWords.setDefaultVehicle) }
        a.tankGallons = "13.2"
        act { _ = a.save() }
        #expect(store.vehicles.map(\.isDefault) == [false, true] && store.vehicles[0].vehicle.tankGallons == 13.2)
    }

    /// The same field changed in two windows: the later Save wins.
    @Test func aSaveWinsOnAFieldBothWindowsChanged() throws {
        let store = makeStore()
        add("Van", 18, to: store)
        let van = try #require(store.vehicles.first?.vehicle)
        let a = VehicleFormModel(store: store, catalog: nil, editing: van, locale: en, undoManager: undo)
        let b = VehicleFormModel(store: store, catalog: nil, editing: van, locale: en, undoManager: undo)
        b.name = "Camper"
        act { _ = b.save() }
        a.name = "Bus"
        act { _ = a.save() }
        #expect(store.vehicles.map(\.vehicle.name) == ["Bus"])
    }

    /// Another window makes the Van a Diesel; A's form, opened on it as Gas, picks Premium and saves. The Van stays a Diesel on Diesel,
    /// and A's Save, which changes nothing that stands, writes nothing, yet reports success, so the form closes.
    @Test func aGradeSavedOverAnotherWindowsKindIsKeptToTheKind() throws {
        let store = makeStore()
        add("Van", 18, to: store)
        let van = try #require(store.vehicles.first?.vehicle)
        let a = VehicleFormModel(store: store, catalog: nil, editing: van, locale: en, undoManager: undo)
        let b = VehicleFormModel(store: store, catalog: nil, editing: van, locale: en, undoManager: undo)
        b.kind = .diesel
        act { _ = b.save() }
        a.fuelGrade = .premium
        let revision = store.revision
        var closes = false
        act { closes = a.save() }
        let kept = try #require(store.vehicles.first?.vehicle)
        #expect(kept.kind == .diesel && kept.fuelGrade == .diesel && store.revision == revision)
        #expect(closes, "Save still reports success, so the form closes")
    }

    /// A Save with nothing changed writes nothing, even from a form opened before another window renamed the vehicle: no write, no
    /// undo step, the revision as it was, and the rename stays.
    @Test func aSaveWithNothingChangedWritesNothing() throws {
        let store = makeStore(), windowA = UndoManager()
        windowA.groupsByEvent = false
        add("Van", 18, to: store)
        var van = try #require(store.vehicles.first?.vehicle)
        let a = VehicleFormModel(store: store, catalog: nil, editing: van, locale: en, undoManager: windowA)
        van.name = "Camper"
        act { store.saveVehicle(van, makeDefault: false, actionName: CostsWords.editVehicle) }
        let revision = store.revision
        windowA.beginUndoGrouping()
        #expect(a.save())
        windowA.endUndoGrouping()
        #expect(store.revision == revision && store.vehicles.first?.vehicle.name == "Camper")
        #expect(windowA.undoActionName.isEmpty, "no undo step")
    }

    /// The switch is written only on Save: switched on and then left (Cancel), the Garage is as it was.
    @Test func aSwitchFlippedThenCancelledChangesNothing() {
        let store = makeStore()
        add("Camry", 32, to: store)
        add("Van", 18, to: store)
        let revision = store.revision, garage = store.vehicles
        let form = VehicleFormModel(store: store, catalog: nil, editing: garage[1].vehicle, locale: en, undoManager: undo)
        form.isDefault = true
        #expect(form.isDefault && form.hasChanges)
        #expect(store.revision == revision && store.vehicles == garage)
    }

    /// Delete Vehicle is offered on a saved vehicle's form only, never in the Add form.
    @Test func deleteIsOfferedOnlyOnASavedVehicle() {
        let form = manual(makeStore())
        form.name = "Van"
        form.combined = "18"
        #expect(!form.canDelete)
        act { _ = form.save() }
        #expect(form.canDelete)
    }

    /// Delete Vehicle is one undo step under that name; its Undo brings the vehicle back in its place, the default again.
    @Test func deleteIsOneStepAndItsUndoBringsTheDefaultBack() {
        let store = makeStore()
        add("Camry", 32, to: store)
        add("Van", 18, to: store)
        let garage = store.vehicles
        let form = VehicleFormModel(store: store, catalog: nil, editing: garage[0].vehicle, locale: en, undoManager: undo)
        act { form.delete() }
        #expect(store.vehicles.map(\.vehicle.name) == ["Van"] && store.vehicles[0].isDefault && undo.undoActionName == "Delete Vehicle")
        undo.undo()
        #expect(store.vehicles == garage, "back in its place, the default again")
    }

    /// The switch shows what the Garage gives until he switches it. A form on the Van: another window deletes the Camry, the default, so
    /// the Van takes it; the switch shows on and locked, and cannot be turned off. An Add form opened on an empty Garage shows it on and
    /// locked; once another window adds a vehicle it shows off and free, and Save writes it as it shows.
    @Test func theSwitchFollowsTheGarageUntilHeSwitchesIt() {
        let store = makeStore()
        add("Camry", 32, to: store)
        add("Van", 18, to: store)
        let van = VehicleFormModel(store: store, catalog: nil, editing: store.vehicles[1].vehicle, locale: en, undoManager: undo)
        #expect(!van.isDefault && !van.isDefaultLocked)
        act { store.deleteVehicle(id: store.vehicles[0].vehicle.id, actionName: CostsWords.deleteVehicle) }
        #expect(van.isDefault && van.isDefaultLocked && !van.hasChanges, "on and locked; a change in the Garage is not his")
        van.isDefault = false
        #expect(van.isDefault && !van.hasChanges, "the default's switch cannot be turned off, and the write is no change")

        let empty = makeStore()
        let first = manual(empty)
        #expect(first.isDefault && first.isDefaultLocked)
        add("Van", 18, to: empty)
        #expect(!first.isDefault && !first.isDefaultLocked)
        first.name = "Camry"
        first.combined = "32"
        act { _ = first.save() }
        #expect(empty.vehicles.map(\.isDefault) == [true, false], "saved as it showed")
    }

    /// A's form on the Van, the default, with the tank typed; another window deletes the Van. A's form reads as adding it again, offers
    /// no Delete, keeps what he typed, and writes nothing until he saves; its Save adds the Van back as one step named "Add Vehicle". The
    /// other window's Undo of its delete then leaves one Van, not two, the default again.
    @Test func aFormWhoseVehicleAnotherWindowDeletedAddsItBack() {
        let store = makeStore(), windowB = UndoManager()
        windowB.groupsByEvent = false
        add("Camry", 32, to: store)
        add("Van", 18, to: store, makeDefault: true)
        let van = store.vehicles[1].vehicle
        let a = VehicleFormModel(store: store, catalog: nil, editing: van, locale: en, undoManager: undo)
        a.tankGallons = "13.2"
        windowB.beginUndoGrouping()
        store.deleteVehicle(id: van.id, actionName: CostsWords.deleteVehicle, undoManager: windowB)
        windowB.endUndoGrouping()
        #expect(!a.isEditing && a.title == "Vehicle" && a.confirmTitle == "Add" && !a.canDelete && a.tankGallons == "13.2")
        #expect(store.vehicles.map(\.vehicle.name) == ["Camry"], "nothing is written until he saves")
        act { _ = a.save() }
        #expect(undo.undoActionName == "Add Vehicle" && store.vehicles.map(\.vehicle.name) == ["Camry", "Van"])
        windowB.undo()
        #expect(store.vehicles.map(\.vehicle.name) == ["Camry", "Van"], "one Van, not two")
        #expect(store.vehicles.last?.isDefault == true && store.vehicles.last?.vehicle.tankGallons == 13.2, "the default again, as A saved it")
    }

    @Test func everyBundledVehicleFillsAFormItCanSaveUnchanged() async throws {
        // The picker can never fill the form with a figure the form then refuses, changes, or calls overridden: all 50,639 rows, one year
        // held at a time.
        let store = InMemoryCostsStore(now: { .distantPast })
        var checked = 0, refused: [Int] = [], hinted: [Int] = []
        for year in try await catalog.years() {
            let oneYear = EPACatalog()
            for make in try await oneYear.makes(year: year) {
                for model in try await oneYear.models(year: year, make: make) {
                    for row in try await oneYear.trims(year: year, make: make, model: model) {
                        checked += 1
                        let form = VehicleFormModel(store: store, catalog: nil, from: row, locale: en, undoManager: undo)
                        if !garageSameFigures(form.vehicle, row.vehicle()) { refused.append(row.epaID) }
                        if !Field.allCases.allSatisfy({ form.epaHint(for: $0) == nil }) { hinted.append(row.epaID) }
                    }
                }
            }
        }
        #expect(checked == 50_639)
        #expect(refused.isEmpty, "\(refused.count) refused or changed: \(refused.prefix(10))")
        #expect(hinted.isEmpty, "\(hinted.count) called overridden: \(hinted.prefix(10))")
    }

    @Test func theContainerMakesAFormOnlyForAVehicleInAStore() throws {
        let container = try AppContainer.test()
        let store = makeStore()
        act { store.saveVehicle(Vehicle(name: "Van", kind: .gas, combinedMPG: 18), makeDefault: false, actionName: CostsWords.addVehicle) }
        let id = try #require(store.vehicles.first?.vehicle.id)
        #expect(container.makeVehicleFormModel(store: nil, editing: id, undoManager: nil)?.name == nil)
        #expect(container.makeVehicleFormModel(store: store, editing: UUID(), undoManager: undo)?.name == nil)
        #expect(container.makeVehicleFormModel(store: store, editing: id, undoManager: undo)?.name == "Van")
    }
}

/// What the form would save has the figures, kind, grade and EPA id the catalogue gave.
func garageSameFigures(_ saved: Vehicle?, _ picked: Vehicle) -> Bool {
    guard let saved, saved.kind == picked.kind, saved.fuelGrade == picked.fuelGrade, saved.epaID == picked.epaID else { return false }
    let mpg: [Double?] = [saved.cityMPG, saved.highwayMPG, saved.combinedMPG]
    let epa: [Double?] = [picked.cityMPG, picked.highwayMPG, picked.combinedMPG]
    return mpg == epa && saved.kWhPer100Miles == picked.kWhPer100Miles && saved.rangeMiles == picked.rangeMiles
}
