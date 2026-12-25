import Foundation
import Testing
@testable import IterFeatures

/// The road-trip levels and sheets in the navigator (items 2 to 6 of the hosts): the Garage alone, the trip's vehicle chooser and Summary as levels of the
/// trip's own stack, Trip Settings and the vehicle sheet as sheets. Each is refused while the container has no costs store (`hasCostsStore`), so none is
/// reachable in a live container.
@MainActor
@Suite("Road-trip routes") struct RoadTripRoutesTests {
    static func navigator(store: Bool = true) -> AppNavigator {
        let navigator = AppNavigator()
        navigator.hasCostsStore = store
        return navigator
    }

    let trip = UUID(), other = UUID(), stop = UUID(), vehicle = UUID()

    // MARK: Launch states

    @Test func theLaunchSwitchesParse() {
        #expect(PanelState(launchValue: "garage") == .garage && PanelState(launchValue: "VEHICLE") == .vehicle && PanelState(launchValue: "summary") == .summary)
        #expect(LaunchSheet(launchValue: "vehicle") == .vehicle && LaunchSheet(launchValue: "tripSettings") == .tripSettings)
        #expect(LaunchSheet(launchValue: "TRIPSETTINGS") == .tripSettings)
        let options = LaunchOptions(arguments: ["-IterPanel", "summary", "-IterSheet", "tripSettings"])
        #expect(options.panel == .summary && options.sheet == .tripSettings)
    }

    @Test func garageIsTheOnlyLevelWithAStore() {
        let navigator = Self.navigator()
        navigator.apply(.garage)
        #expect(navigator.path == [.garage] && navigator.top == .garage && navigator.canGoBack)
        let without = Self.navigator(store: false)
        without.apply(.garage)
        #expect(without.path.isEmpty, "no store: Home")
    }

    @Test func vehicleAndSummaryOpenTheTripsLevelOverTheTrip() {
        for (state, level) in [(PanelState.vehicle, PanelRoute.tripVehicle(trip)), (.summary, .tripSummary(trip))] {
            let navigator = Self.navigator()
            navigator.apply(state, tripID: trip)
            #expect(navigator.path == [.trip(trip), level], "\(state)")
            #expect(navigator.split.trip == trip && navigator.split.inspector == [level] && navigator.split.sidebar.isEmpty, "the trip's own stack holds it: \(state)")
            let without = Self.navigator(store: false)
            without.apply(state, tripID: trip)
            #expect(without.path == [.trip(trip)], "no store: the plain trip, \(state)")
            let noTrip = Self.navigator()
            noTrip.apply(state, tripID: nil)
            #expect(noTrip.path.isEmpty, "no trip: Home, \(state)")
        }
    }

    @Test func theLaunchSheetsNeedAStoreAndTheTripsVehicle() {
        let navigator = Self.navigator()
        navigator.apply(.trip, tripID: trip, sheet: .vehicle, tripVehicleID: vehicle)
        #expect(navigator.panelSheet == .vehicle(editing: vehicle, chooseFor: nil), "the trip's vehicle's form")
        let picker = Self.navigator()
        picker.apply(.trip, tripID: trip, sheet: .vehicle)
        #expect(picker.panelSheet == .vehicle(editing: nil, chooseFor: nil), "no vehicle: the picker")
        let settings = Self.navigator()
        settings.apply(.trip, tripID: trip, sheet: .tripSettings)
        #expect(settings.panelSheet == .tripSettings(tripID: trip))
        for sheet in [LaunchSheet.vehicle, .tripSettings] {
            let none = Self.navigator(store: false)
            none.apply(.trip, tripID: trip, sheet: sheet, tripVehicleID: vehicle)
            #expect(none.panelSheet == nil, "no store: ignored, \(sheet)")
        }
        let noTrip = Self.navigator()
        noTrip.apply(.home, sheet: .tripSettings)
        #expect(noTrip.panelSheet == nil, "Trip Settings needs a trip")
    }

    // MARK: The trip's stack

    @Test func theChooserAndSummaryAreLevelsOfTheTripsStackNotTheSidebars() {
        let navigator = Self.navigator()
        navigator.apply(.trip, tripID: trip)
        navigator.openVehicleChooser(trip: trip)
        navigator.openSummary(trip: trip)
        #expect(navigator.split.inspector == [.tripVehicle(trip), .tripSummary(trip)])
        #expect(navigator.split.sidebar.isEmpty)
    }

    @Test func askedTwiceItIsOneLevel() {
        let navigator = Self.navigator()
        navigator.apply(.trip, tripID: trip)
        navigator.openVehicleChooser(trip: trip)
        navigator.openVehicleChooser(trip: trip)
        #expect(navigator.path == [.trip(trip), .tripVehicle(trip)])
        navigator.openSummary(trip: trip)
        navigator.openVehicleChooser(trip: trip)   // Summary's Vehicle row, with the chooser already under Summary: back to it
        #expect(navigator.path == [.trip(trip), .tripVehicle(trip)])
    }

    @Test func fromSummaryTheChooserStacksOverItAndBackReturnsToSummary() {
        let navigator = Self.navigator()
        navigator.apply(.summary, tripID: trip)
        navigator.openVehicleChooser(trip: trip)
        #expect(navigator.split.inspector == [.tripSummary(trip), .tripVehicle(trip)])
        navigator.back(from: .tripVehicle(trip))
        #expect(navigator.split.inspector == [.tripSummary(trip)] && navigator.split.trip == trip, "Back from the chooser leaves the trip and Summary")
        navigator.back(from: .tripSummary(trip))
        #expect(navigator.split.inspector.isEmpty && navigator.split.trip == trip, "Back from Summary leaves the trip open")
    }

    @Test func fromAStopsCardTheChooserStacksOverTheCard() {
        let navigator = Self.navigator()
        navigator.apply(.trip, tripID: trip)
        navigator.showStop(trip: trip, stop: stop)
        navigator.openVehicleChooser(trip: trip)
        #expect(navigator.split.inspector == [.stop(trip: trip, stop: stop), .tripVehicle(trip)])
        navigator.back(from: .tripVehicle(trip))
        #expect(navigator.split.inspector == [.stop(trip: trip, stop: stop)], "Back returns to the stop's card")
    }

    @Test func closingTheTripRemovesTheLevelsAndAnotherTripRemovesTheFirstOnes() {
        let navigator = Self.navigator()
        navigator.apply(.summary, tripID: trip)
        navigator.openVehicleChooser(trip: trip)
        navigator.closeTrip()
        #expect(navigator.path.isEmpty, "closing the trip takes its levels with it")
        navigator.apply(.summary, tripID: trip)
        navigator.showTrip(other)
        #expect(navigator.path == [.trip(other)], "one trip is open at a time: opening another removes the first trip's levels")
    }

    @Test func aLevelOfAnotherTripOpensThatTripFirst() {
        let navigator = Self.navigator()
        navigator.apply(.trip, tripID: trip)
        navigator.openSummary(trip: other)
        #expect(navigator.path == [.trip(other), .tripSummary(other)])
    }

    @Test func withNoStoreTheNavigatorRefusesEveryRoadTripMove() {
        let navigator = Self.navigator(store: false)
        navigator.apply(.trip, tripID: trip)
        let before = navigator.path
        navigator.openVehicleChooser(trip: trip)
        navigator.openSummary(trip: trip)
        navigator.addStayPrice(trip: trip, stop: stop)
        navigator.openTripSettings(trip: trip)
        navigator.openVehicleSheet(editing: vehicle, chooseFor: trip)
        #expect(navigator.path == before && navigator.panelSheet == nil && navigator.stayPriceRequest == 0)
    }

    // MARK: Summary's moves and the sheets

    @Test func anUnpricedStaysAddPriceOpensItsCardAndAsksForItsTotal() {
        let navigator = Self.navigator()
        navigator.apply(.summary, tripID: trip)
        navigator.addStayPrice(trip: trip, stop: stop)
        #expect(navigator.split.inspector.last == .stop(trip: trip, stop: stop), "the stop's card is on top of the trip")
        #expect(navigator.stayPriceRequest == 1 && navigator.stayPriceStop == stop)
        navigator.addStayPrice(trip: trip, stop: stop)
        #expect(navigator.stayPriceRequest == 2, "asked again: asked again")
    }

    @Test func theSheetsAreRequestedByTheirOwnMoves() {
        let navigator = Self.navigator()
        navigator.openTripSettings(trip: trip)
        #expect(navigator.panelSheet == .tripSettings(tripID: trip))
        navigator.openVehicleSheet(editing: nil, chooseFor: trip)
        #expect(navigator.panelSheet == .vehicle(editing: nil, chooseFor: trip))
        #expect(navigator.sheet == nil, "AppSheet, the old shells', is untouched")
    }

    // MARK: Where the Garage lives (REVIEW-12 finding 9)

    @Test func onTheMacTheGarageOpensTheSettingsWindowNotALevel() {
        let navigator = Self.navigator()
        navigator.garageLivesInSettings = true
        navigator.apply(.garage)
        #expect(navigator.path.isEmpty, "no Garage level in the sidebar")
        #expect(navigator.settingsGarageRequest == 1, "-IterPanel garage asks the app to open Settings on its Garage tab")
        navigator.openGarage()
        #expect(navigator.path.isEmpty && navigator.settingsGarageRequest == 2, "whatever opens the Garage asks again, and pushes nothing")
    }

    @Test func onThePhoneTheGarageStaysALevelAndAskedTwiceIsOne() {
        let navigator = Self.navigator()
        #expect(!navigator.garageLivesInSettings, "the iPhone and the iPad keep the Garage level")
        navigator.openGarage()
        navigator.openGarage()
        #expect(navigator.path == [.garage] && navigator.settingsGarageRequest == 0)
    }

    @Test func withNoStoreNeitherPlaceOpensTheGarage() {
        for inSettings in [true, false] {
            let navigator = Self.navigator(store: false)
            navigator.garageLivesInSettings = inSettings
            navigator.openGarage()
            navigator.apply(.garage)
            #expect(navigator.path.isEmpty && navigator.settingsGarageRequest == 0, "inSettings \(inSettings)")
        }
    }
}
