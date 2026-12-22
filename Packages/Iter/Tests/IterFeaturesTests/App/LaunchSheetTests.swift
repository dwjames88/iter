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
}
