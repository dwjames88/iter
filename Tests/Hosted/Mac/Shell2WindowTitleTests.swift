import AppKit
import Testing
import IterFeatures
import IterShell
@testable import Iter

/// The Mac window's title in a real new-shell window (REVIEW-12 finding 17; DESIGN 2.10: "the title is the context (\"Search\", or the open trip's name)"; 0.1 retires "Find").
@MainActor
@Suite("Window title (Mac)", .serialized, .timeLimit(.minutes(3))) struct Shell2WindowTitleTests {
    @Test func withNoTripOpenTheWindowIsTitledSearch() async throws {
        let h = try Window2Harness(CGSize(width: 1280, height: 820), ["-IterPanel", "home"])
        #expect(await h.wait { h.sidebarWidth > 0 })
        #expect(await h.wait { h.window.title == "Search" }, "the title is \"\(h.window.title)\"")
        #expect(h.window.title != "Find")
    }

    @Test func withATripOpenItIsTheTripsName() async throws {
        let h = try Window2Harness(CGSize(width: 1280, height: 820), ["-IterPanel", "trip"])
        let trip = try #require(h.navigator.split.trip)
        let name = try #require(h.shell.models.library.trips.first { $0.id == trip }?.name)
        #expect(await h.wait { h.window.title == name }, "the title is \"\(h.window.title)\", the trip is \"\(name)\"")
    }
}
