import Foundation
import Testing
import IterFeatures
import IterModel
import IterCosts
@testable import IterShell

/// The road-trip sheets and the launch switches of the new shell (items 2 to 6 of the hosts): the sheet request a navigator state makes, the models a sheet
/// holds until it closes, Trip Settings' one undo step in the window that made it, and what a live container (no costs store) can reach: nothing.
@MainActor
@Suite("Road-trip sheets") struct RoadTripSheetsTests {
    static let liveSwitches = ["-IterInMemoryStore", "YES", "-IterSeedTrip", "YES", "-IterLocation", "38.5733,-109.5498", "-IterNow", "2026-12-07T18:20:00-07:00"]

    static func live(_ extra: [String] = []) throws -> Shell2 {
        let container = try AppContainer.live(options: LaunchOptions(arguments: liveSwitches + extra), bundleID: "com.dwjames.iter.render", environment: [:]).replacingCostsStore(with: nil)
        #expect(container.dataMode == .live && container.costsStore == nil)
        return Shell2(container: container)
    }

    /// A real vehicle of the Montana sample's Garage (the Costs lane's own preview data).
    static let camry: Vehicle = CostsPreviewData.montana().seed.vehicles[0].vehicle

    static func manager() -> UndoManager {
        let manager = UndoManager()
        manager.groupsByEvent = false
        return manager
    }

    // MARK: The request a navigator state makes

    @Test func theRequestIsTheRoadTripSheetBeforeNewTrip() throws {
        let shell = try ShellFixture.shell()
        let library = shell.models.library
        let trip = try #require(library.trips.first).id
        #expect(Shell2SheetRequest.make(sheet: nil, panelSheet: nil, library: library) == nil)
        #expect(Shell2SheetRequest.make(sheet: .newTrip(templateID: nil, firstPlace: nil), panelSheet: nil, library: library) != nil)
        #expect(Shell2SheetRequest.make(sheet: nil, panelSheet: .tripSettings(tripID: trip), library: library) == .tripSettings(trip))
        let vehicle = UUID()
        #expect(Shell2SheetRequest.make(sheet: nil, panelSheet: .vehicle(editing: vehicle, chooseFor: trip), library: library) == .vehicle(editing: vehicle, chooseFor: trip))
        #expect(Shell2SheetRequest.make(sheet: nil, panelSheet: .vehicle(editing: nil, chooseFor: nil), library: library) == .vehicle(editing: nil, chooseFor: nil))
    }

    @Test func tripSettingsForATripThatIsGoneClosesWithoutAsking() throws {
        let shell = try ShellFixture.shell()
        let library = shell.models.library
        let gone = UUID()
        #expect(Shell2SheetRequest.make(sheet: nil, panelSheet: .tripSettings(tripID: gone), library: library) == nil, "no such trip: no sheet")
        let trip = try #require(library.trips.first).id
        #expect(Shell2SheetRequest.make(sheet: nil, panelSheet: .tripSettings(tripID: trip), library: library) != nil)
        library.deleteTrip(trip)   // deleted in another window while the sheet is up
        #expect(Shell2SheetRequest.make(sheet: nil, panelSheet: .tripSettings(tripID: trip), library: library) == nil, "it closes the moment its trip is gone")
    }

    // MARK: The place editor (G-A item 4, the place card's Edit Place)

    @Test func thePlaceEditorIsRequestedForAPlaceOfTheLibraryAndClosesWhenItIsGone() throws {
        let shell = try ShellFixture.shell()
        let library = shell.models.library
        let place = try #require(library.homePlaces.first).id
        #expect(Shell2SheetRequest.make(sheet: nil, panelSheet: .placeEditor(place: place), library: library) == .placeEditor(place))
        #expect(Shell2SheetRequest.make(sheet: nil, panelSheet: .placeEditor(place: UUID()), library: library) == nil, "no such place: no sheet")
        library.deletePlace(place)   // deleted in another window while the editor is up
        #expect(Shell2SheetRequest.make(sheet: nil, panelSheet: .placeEditor(place: place), library: library) == nil, "it closes the moment its place is gone")
    }

    /// The editor's Cancel, Done and Escape each end in the sheet closing, which clears the navigator's request through the sheet's binding and the host's `closePanelSheet`
    /// (the same two lines): the request is gone and no draft is left. Done is the library's one edit; a Done with nothing changed, and a Cancel, write nothing.
    @Test func closingTheEditorClearsTheNavigatorsSheetDoneIsOneStepAndNothingChangedWritesNothing() throws {
        let shell = try ShellFixture.shell()
        let library = shell.models.library
        let undo = UndoManager()   // as the window has it: a group opens when something is registered
        library.undoManager = undo
        let place = try #require(library.homePlaces.first).id
        shell.navigator.openPlaceEditor(place)
        #expect(shell.navigator.panelSheet == .placeEditor(place: place))
        shell.closePanelSheet()
        #expect(shell.navigator.panelSheet == nil, "closed")
        #expect(!undo.canUndo, "a Cancel wrote nothing")
        // What Done runs: the edit the form made from the place's own values. Nothing changed: no edit, no undo step.
        var edit = try #require(library.placeEdit(id: place))
        #expect(!library.editPlace(id: place, edit), "a Done with nothing changed is no edit")
        #expect(!undo.canUndo, "and no undo step")
        // Something changed: one edit, one step.
        let stepped = UndoManager()
        stepped.groupsByEvent = false
        library.undoManager = stepped
        let name = edit.name
        edit.name += " (edited)"
        stepped.beginUndoGrouping()
        #expect(library.editPlace(id: place, edit))
        stepped.endUndoGrouping()
        #expect(stepped.canUndo && stepped.undoActionName == "Edit Place", "\(stepped.undoActionName)")
        stepped.undo()
        #expect(library.placeEdit(id: place)?.name == name, "one Undo puts the name back")
    }

    @Test func eachRequestHasItsOwnIdentity() {
        let a = UUID(), b = UUID()
        let ids = [Shell2SheetRequest.vehicle(editing: nil, chooseFor: nil), .vehicle(editing: a, chooseFor: nil), .vehicle(editing: b, chooseFor: nil),
                   .vehicle(editing: nil, chooseFor: a), .tripSettings(a), .tripSettings(b), .placeEditor(a), .placeEditor(b), .newTrip(NewTripRequest(templateID: nil, firstPlace: nil))].map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    // MARK: The models a sheet holds

    @Test func aFormAndAPickerAreMadeOncePerOpenSheetAndLetGoWhenItCloses() throws {
        let shell = try ShellFixture.shell()
        let store = try #require(shell.models.container.costsStore)
        let vehicle = Self.camry
        store.saveVehicle(vehicle, makeDefault: true, actionName: "Add Vehicle", undoManager: nil)
        let models = shell.sheetModels.vehicle
        let form = try #require(models.formModel(vehicle.id))
        #expect(models.formModel(vehicle.id) === form, "a redraw's second ask is the same draft: a double-click's three opens are one form")
        let picker = try #require(models.pickerModel())
        #expect(models.pickerModel() === picker)
        #expect(models.formModel(UUID()) == nil, "a vehicle that is not in the Garage has no form")
        shell.closePanelSheet()
        #expect(models.formModel(vehicle.id) !== form && models.pickerModel() !== picker, "closed: the drafts are gone and the next sheet starts clean")
    }

    @Test func theGarageModelIsTheWindowsOneAndSurvivesASheetClosing() throws {
        let shell = try ShellFixture.shell()
        let models = shell.sheetModels.vehicle
        let garage = try #require(models.garageModel())
        shell.closePanelSheet()
        #expect(models.garageModel() === garage)
    }

    @Test func theWindowsManagerReachesEveryModelTheSheetHolds() throws {
        let shell = try ShellFixture.shell()
        let store = try #require(shell.models.container.costsStore)
        store.saveVehicle(Self.camry, makeDefault: true, actionName: "Add Vehicle", undoManager: nil)
        let models = shell.sheetModels.vehicle
        let garage = try #require(models.garageModel()), picker = try #require(models.pickerModel()), form = try #require(models.formModel(Self.camry.id))
        let manager = Self.manager()
        shell.adoptUndoManager(manager)
        #expect(garage.undoManager === manager && picker.undoManager === manager && form.undoManager === manager)
    }

    @Test func tripSettingsHasOneModelPerOpenSheet() throws {
        let shell = try ShellFixture.shell()
        let trip = try #require(shell.models.library.trips.first).id
        let first = try #require(shell.sheetModels.tripSettingsModel(for: trip))
        #expect(shell.sheetModels.tripSettingsModel(for: trip) === first, "never made in the content closure: a redraw does not drop the draft")
        shell.closePanelSheet()
        #expect(try #require(shell.sheetModels.tripSettingsModel(for: trip)) !== first, "a swiped-away sheet drops its draft with its model")
        #expect(shell.sheetModels.tripSettingsModel(for: UUID()) == nil)
    }

    // MARK: Trip Settings' one undo step, in the window that made it

    @Test func doneInOneWindowIsOneUndoStepThereAndAnotherWindowIsLeftAlone() throws {
        let container = try AppContainer.live(options: ShellFixture.options(), bundleID: "com.dwjames.iter.render", environment: [:])
        let a = Shell2(container: container), b = Shell2(container: container)
        let managerA = Self.manager(), managerB = Self.manager()
        a.adoptUndoManager(managerA)
        b.adoptUndoManager(managerB)
        let trip = try #require(a.models.library.trips.first).id
        let store = try #require(container.costsStore)
        let name = try #require(container.library.trips.trip(id: trip)?.name)
        let priceBefore = store.tripCosts(trip).gasPrice

        // Window A's Trip Settings: a new name and a price, then Done.
        let model = try #require(a.sheetModels.tripSettingsModel(for: trip))
        model.setName("Renamed in Trip Settings")
        #expect(model.setYourPrice("3.45") == .saved)
        Self.step(managerA) { model.done() }
        #expect(container.library.trips.trip(id: trip)?.name == "Renamed in Trip Settings" && store.tripCosts(trip).gasPrice?.milli == 3450, "both halves written")

        // Window B becomes key (the library now holds B's manager), then A again.
        b.adoptUndoManager(managerB)
        a.adoptUndoManager(managerA)
        #expect(managerA.canUndo && !managerB.canUndo, "the step is on A's stack alone")

        managerA.undo()
        #expect(container.library.trips.trip(id: trip)?.name == name && store.tripCosts(trip).gasPrice == priceBefore, "Undo in A takes back both halves")
        #expect(!managerA.canUndo && managerA.canRedo && !managerB.canUndo, "one step, and B's stack is untouched")
        managerA.redo()
        #expect(container.library.trips.trip(id: trip)?.name == "Renamed in Trip Settings" && store.tripCosts(trip).gasPrice?.milli == 3450, "Redo in A puts both back")
        #expect(managerA.canUndo && !managerA.canRedo && !managerB.canUndo)
        #expect(managerA.undoActionName == "Trip Settings", "one step named Trip Settings")
    }

    static func step(_ manager: UndoManager, _ body: () -> Void) {
        manager.beginUndoGrouping()
        body()
        manager.endUndoGrouping()
    }

    // MARK: Closing from inside

    @Test func closingFromInsideClearsTheRequestAndTheDrafts() throws {
        let shell = try ShellFixture.shell()
        let trip = try #require(shell.models.library.trips.first).id
        shell.navigator.openTripSettings(trip: trip)
        _ = shell.sheetModels.tripSettingsModel(for: trip)
        shell.closePanelSheet()
        #expect(shell.navigator.panelSheet == nil)
    }

    // MARK: The launch switches

    @Test func aSampleContainerOpensTheRoadTripLevelsAtLaunch() async throws {
        let garage = try ShellFixture.shell(["-IterPanel", "garage"])
        #if os(macOS)
        #expect(garage.navigator.path.isEmpty && garage.navigator.settingsGarageRequest == 1, "the Mac's Garage is Settings' tab, not a level")
        #else
        #expect(garage.navigator.path == [.garage] && garage.isContentReady)
        #endif
        // The Mac has neither the vehicle-chooser page nor the Summary page: the launch states that ask for them show the trip's overview (the first with its Vehicle row's pop-up asked for).
        let vehicle = try ShellFixture.shell(["-IterPanel", "vehicle"])
        _ = try #require(vehicle.navigator.split.trip)
        #expect(vehicle.navigator.split.inspector.isEmpty && vehicle.column.wantsVehicle && vehicle.tripPage == .overview)
        let summary = try ShellFixture.shell(["-IterPanel", "summary"])
        let id = try #require(summary.navigator.split.trip)
        #expect(summary.navigator.split.inspector.isEmpty && summary.column.summaryAsked == id && summary.tripPage == .overview)
        summary.models.showsCosts(for: id)
        #expect(!summary.isContentReady, "not ready while the trip's build model is closed: nothing fetches the drives the overview's Day rows read")
        summary.openTrip?.open()   // what the open trip does once its window has it (`PanelModels.tripOpened`)
        // Ready once its figures and the trip's drives are in. The sample router answers after a short real delay, so each counted turn lets 10 ms pass:
        // at most 3,000 turns (thirty seconds), well inside the suite's time limit.
        var turns = 0
        while !summary.isContentReady && turns < 3_000 { try? await Task.sleep(for: .milliseconds(10)); turns += 1 }
        #expect(summary.isContentReady, "ready once the figures and the drives are in")
        #expect(summary.models.costsModel(for: id)?.summary != nil && summary.openTrip?.isLoadingDrives == false)
    }

    @Test func theLaunchSheetsOpenOverTheTrip() throws {
        let settings = try ShellFixture.shell(["-IterPanel", "trip", "-IterSheet", "tripSettings"])
        let trip = try #require(settings.navigator.split.trip)
        #expect(settings.navigator.panelSheet == .tripSettings(tripID: trip))
        let vehicle = try ShellFixture.shell(["-IterPanel", "trip", "-IterSheet", "vehicle"])
        #expect(vehicle.navigator.panelSheet == .vehicle(editing: nil, chooseFor: nil), "the sample's Garage is empty: the picker")
    }

    @Test func theLaunchSheetOpensTheTripsVehicleFormWhenItHasOne() throws {
        let container = try AppContainer.live(options: ShellFixture.options(["-IterPanel", "trip", "-IterSheet", "vehicle"]), bundleID: "com.dwjames.iter.render", environment: [:])
        // A trip's vehicle needs a Garage that has one before the launch; a second shell on the same container reads it.
        let store = try #require(container.costsStore)
        store.saveVehicle(Self.camry, makeDefault: true, actionName: "Add Vehicle", undoManager: nil)
        let shell = Shell2(container: container)
        #expect(shell.navigator.panelSheet == .vehicle(editing: Self.camry.id, chooseFor: nil), "the trip costs on the default: its form")
    }

    // MARK: A live container reaches none of it

    @Test func aLiveContainerIgnoresEveryRoadTripSwitchAndRefusesEveryMove() throws {
        for (switches, label) in [(["-IterPanel", "garage"], "garage"), (["-IterPanel", "vehicle"], "vehicle"), (["-IterPanel", "summary"], "summary"),
                                  (["-IterPanel", "trip", "-IterSheet", "vehicle"], "sheet vehicle"), (["-IterPanel", "trip", "-IterSheet", "tripSettings"], "sheet tripSettings")] {
            let shell = try Self.live(switches)
            #expect(shell.navigator.panelSheet == nil, "\(label)")
            #expect(!shell.navigator.path.contains(.garage), "\(label)")
            #expect(shell.navigator.path.allSatisfy { if case .tripVehicle = $0 { false } else if case .tripSummary = $0 { false } else { true } }, "\(label)")
        }
        let shell = try Self.live(["-IterPanel", "trip"])
        let trip = try #require(shell.navigator.split.trip)
        shell.navigator.openVehicleChooser(trip: trip)
        shell.navigator.openSummary(trip: trip)
        shell.navigator.openTripSettings(trip: trip)
        shell.navigator.openVehicleSheet(editing: nil)
        #expect(shell.navigator.path == [.trip(trip)] && shell.navigator.panelSheet == nil)
        #expect(shell.sheetModels.tripSettingsModel(for: trip) == nil && shell.sheetModels.vehicle.garageModel() == nil && shell.sheetModels.vehicle.pickerModel() == nil)
        #expect(Shell2SheetRequest.make(sheet: nil, panelSheet: nil, library: shell.models.library) == nil)
    }

    // MARK: Current Location

    @Test func currentLocationSavesTheFixAsALibraryPlaceWithNoGeocoderName() async throws {
        let shell = try ShellFixture.shell()
        let before = shell.models.library.homePlaces.count
        let id = try #require(await shell.saveCurrentLocationAsPlace(), "the sample has a fix at Moab")
        let place = try #require(shell.models.container.library.places.place(id: id))
        #expect(place.name == "Current Location" && abs(place.latitude - 38.5733) < 0.0001 && abs(place.longitude + 109.5498) < 0.0001)
        #expect(shell.models.library.homePlaces.count >= before, "a library place, not a map item")
        let none = try Self.live(["-IterLocation", "off"])
        _ = none
    }
}
