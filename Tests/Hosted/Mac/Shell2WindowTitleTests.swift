import AppKit
import Testing
import IterFeatures
import IterShell
@testable import Iter

/// The Mac window's title and subtitle, and the toolbar's place, in a real new-shell window (REVIEW-12 finding 17; DESIGN 2.10). The title is the open trip's name, at every depth of the content column's stack, and the
/// app's own name with no trip open, held by the window and not drawn (the lead's ruling of 25 Dec after the real-window pictures: "Iter", not "Search"; 0.1 retires "Find").
@MainActor
@Suite("Window title (Mac)", .serialized, .timeLimit(.minutes(3))) struct Shell2WindowTitleTests {
    @Test func withNoTripOpenTheWindowIsTitledIter() async throws {
        let h = try Window2Harness(CGSize(width: 1280, height: 820), ["-IterPanel", "home"])
        #expect(await h.wait { h.sidebarWidth > 0 })
        #expect(await h.wait { h.window.title == "Iter" }, "the title is \"\(h.window.title)\"")
        #expect(h.window.title != "Find" && h.window.title != "Search")
        #expect(h.window.subtitle.isEmpty, "no trip, no subtitle: \"\(h.window.subtitle)\"")
        #expect(await h.wait { h.window.titleVisibility == .hidden }, "the title is the Window menu's and Mission Control's, and is not drawn over the map")
    }

    @Test func withATripOpenItIsTheTripsName() async throws {
        let h = try Window2Harness(CGSize(width: 1280, height: 820), ["-IterPanel", "trip"])
        let trip = try #require(h.navigator.split.trip)
        let name = try #require(h.shell.models.library.trips.first { $0.id == trip }?.name)
        #expect(await h.wait { h.window.title == name }, "the title is \"\(h.window.title)\", the trip is \"\(name)\"")
        #expect(await h.wait { h.window.titleVisibility == .visible }, "and it is drawn, over the trip's column")
    }

    /// The title is drawn while a trip is open and only then: opened and closed in one window.
    @Test func theTitleIsDrawnOnlyWhileATripIsOpen() async throws {
        let h = try Window2Harness(CGSize(width: 1280, height: 820), ["-IterPanel", "home"])
        #expect(await h.wait { h.window.title == "Iter" && h.window.titleVisibility == .hidden })
        let trip = try #require(h.shell.models.library.trips.first)
        h.shell.select(.trip(trip.id))
        #expect(await h.wait { h.window.title == trip.name && h.window.titleVisibility == .visible }, "opened: \"\(h.window.title)\", \(h.window.titleVisibility.rawValue)")
        h.navigator.closeTrip()
        #expect(await h.wait { h.window.title == "Iter" && h.window.titleVisibility == .hidden }, "closed: \"\(h.window.title)\", \(h.window.titleVisibility.rawValue)")
    }

    /// A stop pushed over the day keeps the window's title and subtitle: the system takes them from the page on top of the content column, and that page said nothing (the window read "Iter", with no
    /// subtitle, while a stop was open: the first real-window pictures of the three columns).
    @Test func withAStopPushedTheTitleAndTheSubtitleStayTheTripsOwn() async throws {
        let overview = try Window2Harness(CGSize(width: 1280, height: 820), ["-IterPanel", "trip"])
        let trip = try #require(overview.navigator.split.trip)
        let name = try #require(overview.shell.models.library.trips.first { $0.id == trip }?.name)
        #expect(await overview.wait { overview.window.title == name && overview.window.subtitle.contains("days") }, "the overview: \"\(overview.window.title)\" / \"\(overview.window.subtitle)\"")
        let subtitle = overview.window.subtitle

        let pushed = try Window2Harness(CGSize(width: 1280, height: 820), ["-IterPanel", "trip", "-IterOpenStop", "3"])
        #expect(await pushed.wait { pushed.navigator.split.inspector.count == 1 }, "a stop is pushed over the day: \(pushed.navigator.split.inspector)")
        #expect(await pushed.wait { pushed.window.title == name }, "the title with a stop pushed is \"\(pushed.window.title)\", the trip is \"\(name)\"")
        #expect(await pushed.wait { pushed.window.subtitle == subtitle }, "the subtitle with a stop pushed is \"\(pushed.window.subtitle)\", the overview's is \"\(subtitle)\"")
    }

    /// The toolbar's frames in the window, by label.
    private static func itemFrames(_ h: Window2Harness) -> [String: CGRect] {
        var out: [String: CGRect] = [:]
        for item in h.window.toolbar?.items ?? [] where !item.label.isEmpty {
            guard let view = item.view, view.window != nil else { continue }
            out[item.label] = view.convert(view.bounds, to: nil)
        }
        return out
    }

    /// Trip Settings, Add and Share stay where they are on the overview at every depth of the content column's stack: the window's trailing edge. (With a stop pushed they stood at the map's
    /// leading edge, in the first real-window pictures.)
    @Test func theToolbarItemsKeepTheirPlaceWhenAStopIsPushed() async throws {
        let size = CGSize(width: 1280, height: 820)
        let h = try Window2Harness(size, ["-IterPanel", "trip"])
        let trip = try #require(h.navigator.split.trip)
        // (Share is a menu whose view the toolbar does not give a frame in a hosted window; the two that have one stand for the group: they stood 400 pt apart from where they belong.)
        let labels = ["Trip Settings", "Add"]
        #expect(await h.wait { labels.allSatisfy { Self.itemFrames(h)[$0].map { $0.width > 0 } ?? false } }, "the items have frames: \(Self.itemFrames(h))")
        let before = Self.itemFrames(h)
        print("probe[toolbar] overview: \(labels.map { "\($0) \(before[$0] ?? .zero)" })")
        let stop = try #require(h.shell.models.buildModel(for: trip).stops.first).id
        h.shell.models.selectStop(trip: trip, stop: stop)
        #expect(await h.wait { h.navigator.split.inspector.count == 1 })
        for _ in 0..<60 { h.window.contentView?.layoutSubtreeIfNeeded(); await Task.yield() }
        let after = Self.itemFrames(h)
        print("probe[toolbar] stop pushed: \(labels.map { "\($0) \(after[$0] ?? .zero)" })")
        for label in labels {
            let was = try #require(before[label]), now = try #require(after[label])
            #expect(abs(was.minX - now.minX) <= 2 && abs(was.minY - now.minY) <= 2, "\(label) moved from \(was) to \(now) when a stop was pushed")
            #expect(now.minX > size.width / 2, "\(label) is on the window's trailing half: \(now)")
        }
    }
}
