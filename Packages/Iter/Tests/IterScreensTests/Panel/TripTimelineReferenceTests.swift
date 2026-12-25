import Foundation
import SwiftUI
import Testing
@testable import IterFeatures
@testable import IterScreens

/// A road day drawn by the real trip screen: Montana's Sunday (SAMPLE-DATA section 6, frame 15's timeline) through `BuildModel` and `TripView`, with
/// the fixture's drives answered by a router of its own and Kootenai Falls skipped in a costs store. What it shows: Day start under the first Leave,
/// "about" times with no Park row before a stop timed forward, a numbered plate on the fuel stop and the waypoint, the skipped stop in its place
/// after the bridging leg's Leave row, and the drive on from Sandpoint with no Leave row between. The reference is `k5-trip-roadday` (the phone's) and `m3-roadday-380` (the Mac's: the day's page in the content column).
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
        #if os(macOS)
        // The Mac draws a day as the content column's page (DESIGN 1.4): the same Sunday, at the column's 380 pt.
        try await PanelSnapshot.assertMatches(DayPage(models: f.models, tripID: opened.id).background(Color(nsColor: .windowBackgroundColor)), name: "m3-roadday-380", size: CGSize(width: 380, height: 1500))
        #else
        try await PanelSnapshot.assertMatches(root(f), name: "k5-trip-roadday", size: CGSize(width: PanelSize.widths[0], height: 1500))
        #endif
    }

    /// The same Sunday through the app's own Montana seed, with its costs (the Camry, the lodge's night, Kootenai Falls' Skip): the bar with its figures, the Day pane's
    /// Fuel and Day total, the drive into Sandpoint with its fuel line over "Enters PDT (−1 h)" (DESIGN 2.5 acceptance 11). The reference is `k5-trip-roadday-costs` (the phone's) and `m3-roadday-costs-380` (the Mac's).
    @Test func k5TripRoadDayWithCosts() async throws {
        let m = try await TimelineLive.montanaSeeded(day: 1)
        let drive = try #require(TripTimeline.items(day: 1, rows: m.build.rows, locale: TimelineLines.us).compactMap { item -> TimelineItem.Drive? in
            if case .drive(let d) = item.kind, d.index == 3 { d } else { nil }
        }.first)
        #expect(drive.lines.map(TimelineLines.plain) == ["Enters PDT (\u{2212}1 h)"])
        m.models.navigator.apply(.trip, detent: .large, tripID: m.id)
        #if os(macOS)
        try await PanelSnapshot.assertMatches(DayPage(models: m.models, tripID: m.id).background(Color(nsColor: .windowBackgroundColor)), name: "m3-roadday-costs-380", size: CGSize(width: 380, height: 1700))
        #else
        let root = PanelRoot(models: m.models, presentation: PanelSize.presentation, showsBars: true, closesTrip: false)
        try await PanelSnapshot.assertMatches(root, name: "k5-trip-roadday-costs", size: CGSize(width: PanelSize.widths[0], height: 1700))
        #endif
    }
}
