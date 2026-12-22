import Foundation
import Observation
import Testing
import IterCosts
@testable import IterFeatures

/// The Garage (DESIGN 2.14): its rows (the one builder Trip Settings shares), its empty state and foot, its two actions,
/// each through the seam under its undo name, and the words its views take. Figures are the EPA's for the 2023 Toyota Camry LE/SE (45724:
/// 28/39/32, Regular) and the 2022 Tesla Model 3 RWD (45013: 25.5 kWh/100 mi, 272 mi).
@MainActor
@Suite struct CostsGarageTests {
    let clock = CostsTestClock()
    let undo = UndoManager()
    let en = Locale(identifier: "en_US")
    /// Mon Dec 21 2026 19:00 UTC: the EPA file's own year.
    static let december2026 = Date(timeIntervalSince1970: 1_797_879_600)

    let camry = Vehicle(name: "2023 Toyota Camry LE/SE", year: 2023, make: "Toyota", model: "Camry LE/SE",
                        trim: "2.5 L, 4 cyl, Automatic (S8), FWD, 3-mode (Spt/Normal/Eco)", kind: .gas, fuelGrade: .regular, cityMPG: 28,
                        highwayMPG: 39, combinedMPG: 32, epaID: 45724)
    let model3 = Vehicle(name: "2022 Tesla Model 3 RWD", year: 2022, make: "Tesla", model: "Model 3 RWD", kind: .electric,
                         fuelGrade: .electricity, kWhPer100Miles: 25.5, rangeMiles: 272, epaID: 45013)
    let van = Vehicle(name: "Van", kind: .gas, combinedMPG: 18)

    init() {
        undo.groupsByEvent = false
    }

    /// Every write must be inside `act`: there is no run loop here to open and close the undo groups.
    func makeStore() -> InMemoryCostsStore {
        let clock = self.clock
        return InMemoryCostsStore(now: { clock() })
    }

    /// One user action is one undo group, as the run loop makes it in the app.
    func act(_ body: () -> Void) {
        undo.beginUndoGrouping()
        body()
        undo.endUndoGrouping()
    }

    func garage(_ store: InMemoryCostsStore, now: Date = CostsGarageTests.december2026) -> GarageModel {
        GarageModel(store: store, now: { now }, locale: en, undoManager: undo)
    }

    func filled(_ vehicles: [Vehicle]) -> InMemoryCostsStore {
        let store = makeStore()
        for vehicle in vehicles { act { store.saveVehicle(vehicle, makeDefault: false, actionName: CostsWords.addVehicle) } }
        return store
    }

    func detail(_ vehicle: Vehicle) -> String {
        GarageModel.row(GarageVehicle(vehicle: vehicle, isDefault: false, createdAt: .distantPast, updatedAt: .distantPast), locale: en).detail
    }

    @Test func emptyGarage() {
        let empty = garage(makeStore())
        #expect(empty.rows.isEmpty && empty.isEmpty)
        #expect(CostsWords.noVehicles == "No vehicles yet" && CostsWords.noVehiclesDetail == "Add one to see fuel costs.")
        #expect(!garage(filled([van])).isEmpty)
    }

    @Test func rowTextGasAndElectric() {
        let gas = GarageModel.row(GarageVehicle(vehicle: camry, isDefault: true, createdAt: .distantPast, updatedAt: .distantPast), locale: en)
        #expect(gas == GarageRowValue(id: camry.id, title: "2023 Toyota Camry LE/SE", detail: "32 mpg combined · 28 city · 39 highway · Regular",
                                      isDefault: true,
                                      spoken: "2023 Toyota Camry LE/SE, 32 miles per gallon combined, 28 city, 39 highway, Regular, Default vehicle"))
        let electric = GarageModel.row(GarageVehicle(vehicle: model3, isDefault: false, createdAt: .distantPast, updatedAt: .distantPast), locale: en)
        #expect(electric == GarageRowValue(id: model3.id, title: "2022 Tesla Model 3 RWD", detail: "25.5 kWh/100 mi · 272 mi range",
                                           isDefault: false, spoken: "2022 Tesla Model 3 RWD, 25.5 kilowatt hours per 100 miles, 272 miles range"))
    }

    @Test func theSampleVehiclesRow() throws {
        // The row Trip Settings shows for the Montana sample's vehicle is the Garage's.
        let sample = try #require(CostsPreviewData.montana().seed.vehicles.first)
        let row = GarageModel.row(sample, locale: en)
        #expect(row.title == "2023 Toyota Camry LE/SE" && row.detail == "32 mpg combined · 28 city · 39 highway · Regular" && row.isDefault)
        #expect(row.spoken == "2023 Toyota Camry LE/SE, 32 miles per gallon combined, 28 city, 39 highway, Regular, Default vehicle")
    }

    @Test func rowLeavesOutWhatTheVehicleDoesNotHave() {
        #expect(detail(van) == "18 mpg combined · Regular")
        // 2023 Honda Civic 5Dr manual (46142): 22/28/24 on premium.
        #expect(detail(Vehicle(name: "Civic", kind: .gas, fuelGrade: .premium, cityMPG: 22, highwayMPG: 28, combinedMPG: 24))
                == "24 mpg combined · 22 city · 28 highway · Premium")
        // 2023 Toyota Prius Prime SE (47229): 53/51/52 on regular, 26 kWh/100 mi, 45 mi. A plug-in hybrid is costed on gas and reads as gas.
        #expect(detail(Vehicle(name: "Prius Prime", kind: .plugInHybrid, cityMPG: 53, highwayMPG: 51, combinedMPG: 52, kWhPer100Miles: 26,
                               rangeMiles: 45)) == "52 mpg combined · 53 city · 51 highway · Regular")
        // kWh per 100 mi always to one decimal (6.1); an electric vehicle with no range shows its economy alone.
        let leaf = Vehicle(name: "Leaf", kind: .electric, fuelGrade: .electricity, kWhPer100Miles: 25)
        #expect(detail(leaf) == "25.0 kWh/100 mi")
        let spoken = GarageModel.row(GarageVehicle(vehicle: leaf, isDefault: false, createdAt: .distantPast, updatedAt: .distantPast), locale: en)
            .spoken
        #expect(spoken == "Leaf, 25.0 kilowatt hours per 100 miles")
        #expect(detail(Vehicle(name: "Bare", kind: .electric, fuelGrade: .electricity)) == "")
    }

    @Test func rowsAreTheStoresInOrderAndFollowIt() {
        let store = filled([camry, model3])
        let model = garage(store)
        let expected = store.vehicles.map { GarageModel.row($0, locale: en) }
        #expect(model.rows == expected)
        let titles = model.rows.map { $0.title }, defaults = model.rows.map { $0.isDefault }
        #expect(titles == ["2023 Toyota Camry LE/SE", "2022 Tesla Model 3 RWD"])
        #expect(defaults == [true, false])
        let changed = GarageFlag()
        withObservationTracking { _ = model.rows } onChange: { changed.set() }
        act { store.saveVehicle(van, makeDefault: false, actionName: CostsWords.addVehicle) }
        #expect(changed.isSet, "a view reading the rows is told when the store changes")
        let after = model.rows.map { $0.title }
        #expect(after == ["2023 Toyota Camry LE/SE", "2022 Tesla Model 3 RWD", "Van"])
    }

    @Test func aChoosersRowsAreTheGaragesWithoutTheDefault() {
        let store = filled([camry, model3, van])
        let model = garage(store)
        let rows = model.rows, chooser = model.chooserRows
        #expect(chooser.map { $0.id } == rows.map { $0.id } && chooser.map { $0.title } == rows.map { $0.title })
        #expect(chooser.map { $0.detail } == rows.map { $0.detail }, "the same figures")
        #expect(rows.first?.isDefault == true && rows.first?.spoken.hasSuffix(", Default vehicle") == true)
        #expect(chooser.allSatisfy { !$0.isDefault && !$0.spoken.contains("Default vehicle") })
        #expect(chooser.first?.spoken == "2023 Toyota Camry LE/SE, 32 miles per gallon combined, 28 city, 39 highway, Regular")
        #expect(GarageModel.chooserRows(store.vehicles, locale: en) == chooser, "the static and the property are one function")
    }

    /// The chooser's Edit button is spoken with the vehicle's name, never its trim: a picked vehicle, and one entered by hand with none.
    @Test func theChoosersEditButtonNamesItsVehicle() {
        let rows = GarageModel.chooserRows(filled([camry, van]).vehicles, locale: en)
        #expect(CostsWords.Garage.edit == "Edit")
        #expect(rows.map { CostsWords.Garage.editSpoken($0.title) } == ["Edit 2023 Toyota Camry LE/SE", "Edit Van"])
    }

    /// A seeded Garage is held to the store's grade rule as every write is: an electric vehicle seeded on a gas grade is stored on
    /// electricity, and a Diesel on Premium on Diesel.
    @Test func aSeededVehicleIsKeptOnAGradeItsKindTakes() {
        let ev = Vehicle(name: "EV", kind: .electric, kWhPer100Miles: 25)
        let truck = Vehicle(name: "Truck", kind: .diesel, fuelGrade: .premium, combinedMPG: 20)
        let seeded = [ev, truck].enumerated().map { index, vehicle in
            GarageVehicle(vehicle: vehicle, isDefault: index == 0, createdAt: Date(timeIntervalSince1970: Double(index)),
                          updatedAt: Date(timeIntervalSince1970: Double(index)))
        }
        let store = InMemoryCostsStore(now: { .distantPast }, seed: CostsSeed(vehicles: seeded))
        #expect(store.vehicles.map(\.vehicle.fuelGrade) == [.electricity, .diesel])
    }

    @Test func footHasTheCreditAndTheFilesDate() {
        let store = makeStore()
        // MANIFEST.json's "2026-11-20", a Friday, read in UTC whatever the Mac's zone; the year only when it is not the current one (6.1).
        // Frame 18 words it "EPA file of Nov 20, 2026."; the date takes 6.1's form, which the text (2.14, R11-4) sets.
        #expect(garage(store).foot == ["Courtesy of FuelEconomy.gov, U.S. Dept. of Energy.", "EPA file of Fri, Nov 20."])
        #expect(garage(store, now: CostsPreviewData.montanaNow).foot
                == ["Courtesy of FuelEconomy.gov, U.S. Dept. of Energy.", "EPA file of Fri, Nov 20, 2026."])
    }

    @Test func withoutTheFilesDateTheFootIsTheCreditAlone() {
        #expect(GarageModel.foot(fileDate: nil, now: Self.december2026, locale: en) == ["Courtesy of FuelEconomy.gov, U.S. Dept. of Energy."])
    }

    @Test func defaultMovesWithSetDefault() {
        let store = filled([camry, model3])
        let model = garage(store)
        act { model.setDefault(model3.id) }
        let moved = model.rows.map { $0.isDefault }
        #expect(moved == [false, true])
        #expect(undo.undoActionName == "Set Default Vehicle")
        undo.undo()
        let back = model.rows.map { $0.isDefault }
        #expect(back == [true, false])
        let revision = store.revision
        act { model.setDefault(camry.id) }
        act { model.setDefault(UUID()) }
        #expect(store.revision == revision, "the default again, or a vehicle not in the Garage, writes nothing")
    }

    @Test func deletingTheDefaultPromotesTheEarliestAndUndoBringsItBack() {
        let store = filled([camry, model3, van])
        let model = garage(store)
        act { model.delete(camry.id) }
        let titles = model.rows.map { $0.title }, defaults = model.rows.map { $0.isDefault }
        #expect(titles == ["2022 Tesla Model 3 RWD", "Van"])
        #expect(defaults == [true, false])
        #expect(undo.undoActionName == "Delete Vehicle")
        undo.undo()
        let restored = model.rows.map { $0.title }, restoredDefaults = model.rows.map { $0.isDefault }
        #expect(restored == ["2023 Toyota Camry LE/SE", "2022 Tesla Model 3 RWD", "Van"])
        #expect(restoredDefaults == [true, false, false])
    }

    @Test func deletingATripsVehicleFallsBack() {
        let store = filled([camry, van])
        let tripID = UUID()
        act { store.setTripCosts(TripCostFields(vehicleID: van.id), for: tripID, actionName: "Vehicle") }
        let model = garage(store)
        act { model.delete(van.id) }
        #expect(store.costingVehicle(forTrip: tripID)?.id == camry.id, "the trip reads the default")
        #expect(store.tripCosts(tripID).vehicleID == van.id, "and its field is not rewritten")
        act { model.delete(camry.id) }
        #expect(store.costingVehicle(forTrip: tripID) == nil, "no vehicle: Choose Vehicle")
        #expect(model.isEmpty)
        undo.undo()
        undo.undo()
        #expect(store.costingVehicle(forTrip: tripID)?.id == van.id, "Undo gives the trip its own vehicle back")
    }

    @Test func theSheetsWordsAreDESIGNs() {
        typealias Level = VehiclePickerModel.Level
        let levels = [Level.year, .make, .model, .trim].map { $0.title }
        #expect(levels == ["Year", "Make", "Model", "Trim"])
        #expect(Level.year.spoken("2023") == "Year, 2023" && Level.make.spoken("Toyota") == "Make, Toyota")
        let fields = VehicleFormModel.Field.allCases.map { $0.title }
        #expect(fields == ["City", "Highway", "Combined", "kWh per 100 mi", "Range", "Tank"])
        let units = VehicleFormModel.Field.allCases.map { $0.unit }
        #expect(units == ["mpg", "mpg", "mpg", nil, "mi", "gal"])
        let prompts = VehicleFormModel.Field.allCases.map { $0.prompt }
        #expect(prompts == [nil, nil, nil, nil, nil, "Optional"])
        let places = VehicleFormModel.Field.allCases.map { $0.places }
        #expect(places == [0, 0, 0, 1, 0, 1], "a number pad for whole figures, a decimal pad for kWh and the tank")
        let kinds = Vehicle.Kind.allCases.map { CostsWords.Garage.kindName($0) }
        #expect(kinds == ["Gas", "Diesel", "Hybrid", "Plug-in Hybrid", "Electric"])
        let words = [CostsWords.Garage.title, CostsWords.Garage.defaultVehicle, CostsWords.Garage.delete, CostsWords.cancel,
                     CostsWords.Garage.next, CostsWords.Garage.add, CostsWords.Garage.save, CostsWords.done, CostsWords.Garage.name,
                     CostsWords.Garage.kind, CostsWords.fuelGrade, CostsWords.Garage.reset]
        #expect(words == ["Garage", "Default vehicle", "Delete", "Cancel", "Next", "Add", "Save", "Done", "Name", "Kind", "Fuel grade", "Reset"])
        #expect(CostsWords.Garage.back == "Back" && CostsWords.Garage.opensVehicle == "Opens the vehicle")
        // Frame 18's: the sheet's title, the figures' section and its footer.
        let frame = [CostsWords.Garage.sheetTitle, CostsWords.Garage.fuelEconomy, CostsWords.Garage.fromEPA]
        #expect(frame == ["Vehicle", "Fuel economy", "From the EPA data. A figure you change shows Reset."])
    }

    @Test func theContainerMakesAGarageOnlyWithAStore() throws {
        let container = try AppContainer.test()
        #expect(container.makeGarageModel(store: nil, undoManager: nil)?.rows == nil)
        #expect(container.makeGarageModel(store: makeStore(), undoManager: undo)?.rows == [])
    }
}

/// Set once from any thread, read on the test's.
final class GarageFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    func set() { lock.withLock { value = true } }
    var isSet: Bool { lock.withLock { value } }
}
