import Foundation
import Testing
@testable import IterFeatures
@testable import IterScreens

/// Back and Close (DESIGN 2.4 chrome, R3, L6): the leading edge of a level's bar has Back where there is a stack to go back in, Close only
/// on the trip's root page in the inspector, and never both. A card never has a Close.
@MainActor @Suite struct PanelBarLeadingTests {
    let id = UUID(), stop = UUID()

    @Test func theTripsRootPageHasCloseAndEveryPushedLevelHasBack() {
        #expect(PanelScreen.trip(id).barLeading(canGoBack: true) == .close, "the trip has no stack to go back in")
        #expect(PanelScreen.trip(id).barLeading(canGoBack: false) == .close)
        for screen in [PanelScreen.place(id), .stop(trip: id, stop: stop), .results, .suggestions, .seeAll, .homeOverGo] {
            #expect(screen.barLeading(canGoBack: true) == .back, "\(screen)")
            #expect(screen.barLeading(canGoBack: false) == .none, "\(screen): nothing to go back to, and never a Close")
        }
        #expect(PanelScreen.home.barLeading(canGoBack: true) == .none && PanelScreen.goTray.barLeading(canGoBack: true) == .none)
    }
}
