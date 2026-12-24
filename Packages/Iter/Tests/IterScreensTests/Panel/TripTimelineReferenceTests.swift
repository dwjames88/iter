import Foundation
import SwiftUI
import Testing
@testable import IterFeatures
@testable import IterScreens

/// A road day drawn by the real trip screen: Montana's Sunday (SAMPLE-DATA section 6, frame 15's timeline) through `BuildModel` and `TripView`, with
/// the fixture's drives answered by a router of its own and Kootenai Falls skipped in a costs store. What it shows: Day start under the first Leave,
/// "about" times with no Park row before a stop timed forward, a numbered plate on the fuel stop and the waypoint, the skipped stop in its place
/// after the bridging leg's Leave row, and the drive on from Sandpoint with no Leave row between. The reference is `k5-trip-roadday`.
/// The trip-costs views (the fuel lines under a drive, the Costs bar, the Day pane) are not on this screen yet: nothing here draws them.
@MainActor @Suite("Timeline: the road day drawn", .serialized) struct TripTimelineReferenceTests {
    private func root(_ f: PanelFixture) -> some View {
        PanelRoot(models: f.models, presentation: PanelSize.presentation, showsBars: true, closesTrip: false)
    }

    @Test func k5TripRoadDay() async throws {
        let f = try PanelFixture()
        let opened = try #require(await TimelineLive.montana(f))
        // The screen is what the mapping says it is: the day's rows, then the picture.
        let day = TimelineLines.lines(TripTimeline.items(day: 1, rows: opened.model.rows, locale: TimelineLines.us, unit: opened.model.header?.distanceUnit ?? .miles))
        #expect(day == [
            "8:00 AM Leave Lodge at Whitefish Lake · Day start",
            "1 h 37 min · 89.6 mi · Sample",
            "about 9:37 AM · 3 Libby",
            "9:52 AM Leave Libby · No fixed arrival",
            "Kootenai Falls · Skipped",
            "2 h 1 min · 105.3 mi · Sample",
            "Enters PDT (\u{2212}1 h)",
            "about 10:53 AM · 4 Sandpoint",
            "1 h 25 min · 72.9 mi · Sample",
            "about 12:18 PM · 5 Spokane",
        ], "\(day)")
        f.navigator.apply(.trip, detent: .large, tripID: opened.id)
        try await PanelSnapshot.assertMatches(root(f), name: "k5-trip-roadday", size: CGSize(width: PanelSize.widths[0], height: 1500))
    }
}
