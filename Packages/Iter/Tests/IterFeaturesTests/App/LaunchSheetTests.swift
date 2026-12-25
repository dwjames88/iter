import Foundation
import Testing
import IterModel
@testable import IterFeatures

/// `-IterSheet newTrip` (R17-7): parsed by `LaunchOptions`, and turned into the navigator's sheet by `apply`, with the place a place-card
/// launch opened as the first stop. An unknown value is ignored, as the other switches' are.
@MainActor
@Suite("Launch sheet") struct LaunchSheetTests {
    @Test func theSwitchParsesInAnyCaseAndIgnoresWhatItDoesNotKnow() {
        #expect(LaunchOptions(arguments: ["-IterSheet", "newTrip"]).sheet == .newTrip)
        #expect(LaunchOptions(arguments: ["-IterSheet", "NEWTRIP"]).sheet == .newTrip)
        #expect(LaunchOptions(arguments: ["-IterSheet", "bogus"]).sheet == nil)
        #expect(LaunchOptions(arguments: ["-IterSheet", ""]).sheet == nil)
        #expect(LaunchOptions(arguments: ["-IterSheet"]).sheet == nil, "a switch with no value")
        #expect(LaunchOptions(arguments: ["-IterPanel", "home"]).sheet == nil, "absent")
        #expect(LaunchOptions().sheet == nil)
    }

    @Test func theSwitchKeepsTheOtherSwitchesAsTheyWere() {
        let options = LaunchOptions(arguments: ["-IterShell", "new", "-IterPanel", "place", "-IterSheet", "newTrip", "-IterClock", "12"])
        #expect(options.shell == .new && options.panel == .place && options.clock == .twelveHour && options.sheet == .newTrip)
    }

    @Test func applyPresentsNewTripWithNoFirstPlaceFromHome() {
        let navigator = AppNavigator()
        navigator.apply(.home, sheet: .newTrip)
        #expect(navigator.sheet == .newTrip(templateID: nil, firstPlace: nil))
    }

    @Test func applyGivesNewTripThePlaceThePanelOpened() {
        let navigator = AppNavigator()
        let place = UUID()
        navigator.apply(.place, tripID: UUID(), placeID: place, sheet: .newTrip)
        #expect(navigator.sheet == .newTrip(templateID: nil, firstPlace: place), "the place card's New Trip…")
        #expect(navigator.path == [.place(place)], "the panel is still on the card under the sheet")
    }

    @Test func aPlaceThatIsNotTheStateIsNotTheFirstPlace() {
        let navigator = AppNavigator()
        navigator.apply(.trip, tripID: UUID(), placeID: UUID(), sheet: .newTrip)
        #expect(navigator.sheet == .newTrip(templateID: nil, firstPlace: nil))
    }

    @Test func withoutTheSwitchNothingIsPresented() {
        let navigator = AppNavigator()
        navigator.apply(.home, sheet: nil)
        navigator.apply(.place, placeID: UUID())
        #expect(navigator.sheet == nil)
    }

    // MARK: The place editor (G-A item 4)

    @Test func thePlaceEditorSwitchParsesAndOpensTheEditorOverThePlaceThePanelOpened() {
        #expect(LaunchOptions(arguments: ["-IterSheet", "placeEditor"]).sheet == .placeEditor)
        #expect(LaunchOptions(arguments: ["-IterSheet", "PLACEEDITOR"]).sheet == .placeEditor)
        let navigator = AppNavigator()
        let place = UUID()
        #expect(!navigator.hasCostsStore, "the editor needs no costs store")
        navigator.apply(.place, tripID: UUID(), placeID: place, sheet: .placeEditor)
        #expect(navigator.panelSheet == .placeEditor(place: place), "\(String(describing: navigator.panelSheet))")
        #expect(navigator.path == [.place(place)], "the panel is still on the card under the sheet")
        #expect(navigator.sheet == nil, "and it is the panel's sheet, not New Trip")
    }

    @Test func thePlaceEditorIsAskedForOnlyOverAPlace() {
        for state in [PanelState.home, .trip, .results, .suggest, .go] {
            let navigator = AppNavigator()
            navigator.apply(state, tripID: UUID(), placeID: UUID(), sheet: .placeEditor)
            #expect(navigator.panelSheet == nil, "\(state): there is no place on the panel to edit")
        }
        let navigator = AppNavigator()
        navigator.apply(.place, sheet: .placeEditor)
        #expect(navigator.panelSheet == nil, "a place card with no place")
    }

    @Test func openPlaceEditorIsTheCardsEditPlace() {
        let navigator = AppNavigator()
        let place = UUID()
        navigator.openPlaceEditor(place)
        #expect(navigator.panelSheet == .placeEditor(place: place))
    }
}
