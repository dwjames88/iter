import MapKit
import SwiftUI
import Testing
import UIKit
import IterFeatures
import IterMap
import IterModel
import IterScreens
import IterShell
@testable import Iter

/// A pushed level names itself in the bar at the small detent (DESIGN 2.4 chrome, 2.5).
@MainActor
@Suite(.serialized) struct Shell2BarTitleTests {
    // MARK: A pushed level's name in the bar at the small detent

    @Test func aPushedTripAndAPushedCardNameThemselvesInTheBarAtTheSmallDetentOnly() async throws {
        let h = try PanelHarness(["-IterPanel", "home"])
        let library = h.shell.models.library
        let trip = try #require(library.trips.first), place = try #require(library.homePlaces.first)
        func title(_ page: UIViewController?) -> String { page?.navigationItem.title ?? "" }

        h.navigator.showTrip(trip.id)
        #expect(await h.wait { h.pages.count == 2 })
        #expect(await h.wait { title(h.pages.last).isEmpty }, "at medium the trip's own name is on screen, and the bar has no title")
        h.navigator.detent = .small
        #expect(await h.wait { title(h.pages.last) == trip.name }, "at small the bar says which trip: \(title(h.pages.last))")
        h.navigator.back()
        #expect(await h.wait { h.pages.count == 1 })

        h.navigator.detent = .medium
        h.shell.models.openPlace(place.id)
        h.navigator.showPlace(place.id)
        #expect(await h.wait { h.pages.count == 2 })
        #expect(title(h.pages.last).isEmpty, "a card at medium: no title")
        h.navigator.detent = .small
        #expect(await h.wait { title(h.pages.last) == place.name }, "a card at small names its place: \(title(h.pages.last))")
    }
}
