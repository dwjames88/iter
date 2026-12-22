import Foundation
import Testing
@testable import IterFeatures
@testable import IterScreens

/// Back and Close (DESIGN 2.4 chrome, R3, L6): the leading edge of a level's bar has Back where there is a stack to go back in, Close only
/// on the trip's root page in the inspector, and never both. A card never has a Close.
@MainActor @Suite struct PanelBarLeadingTests {
    let id = UUID(), stop = UUID()

    @Test func theTripsRootPageHasCloseOnlyInTheInspectorAndEveryPushedLevelHasBack() {
        #expect(PanelScreen.trip(id).barLeading(canGoBack: true, closesTrip: true) == .close, "the inspector's trip has no stack to go back in")
        #expect(PanelScreen.trip(id).barLeading(canGoBack: false, closesTrip: true) == .close)
        #expect(PanelScreen.trip(id).barLeading(canGoBack: true) == .back, "the iPhone's trip is a pushed level: Back, never Close (R10-3)")
        #expect(PanelScreen.trip(id).barLeading(canGoBack: false) == .none)
        for screen in [PanelScreen.place(id), .stop(trip: id, stop: stop), .results, .suggestions, .seeAll, .homeOverGo] {
            #expect(screen.barLeading(canGoBack: true, closesTrip: true) == .back, "\(screen): a pushed level has Back, even in the inspector")
            #expect(screen.barLeading(canGoBack: false) == .none, "\(screen): nothing to go back to, and never a Close")
        }
        #expect(PanelScreen.home.barLeading(canGoBack: true) == .none && PanelScreen.goTray.barLeading(canGoBack: true) == .none)
    }
}
