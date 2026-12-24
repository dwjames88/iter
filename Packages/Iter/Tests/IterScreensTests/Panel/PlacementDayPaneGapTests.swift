import Foundation
import SwiftUI
import Testing
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

// The lead's ruling of 11:15Z, 24 Dec, from the hosts worker's iPhone shot of Summary: in a day card's pairs the zone under a time ("8:47 PM" over "MST") ran straight into
// the labels of the next row ("Stops", "Fuel"). FactPairs alone keeps its row gap (FactPairsRowGapTests passes on the phone before any change), so the cause is in how the
// Day pane is drawn in Summary: a plain Button around the card (DayPane.swift, `onSelectDay`), which the trip screen's own Day pane does not have. Measured with the
// frames the pane reports: where the first row's value ends and where the second row's label starts, in both forms.

@MainActor @Suite("Placement: the Day pane's row gap with a zone under a time", .serialized) struct PlacementDayPaneGapTests {
    private let us = TimelineLines.us
    private let pacific = TimeZone(identifier: "America/Los_Angeles")!

    /// Canyon Country's first day on a Pacific phone: Moab's clock is Mountain, so "Leave 8:47 PM" and "Arrive 8:54 PM" carry MST.
    private func pane(opens: Bool) async throws -> DayPane {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry).id
        let build = f.models.buildModel(for: id)
        let costs = try #require(f.models.costsModel(for: id))
        let schedule = try #require(build.dayFacts.first { $0.dayIndex == 0 })
        return DayPane(schedule, costs.days[0], deviceZone: pacific, today: f.models.library.today, onSelectDay: opens ? {} : nil)
    }

    private func gaps(_ opens: Bool) async throws -> (wrapped: Int, gaps: [(width: CGFloat, gap: CGFloat)]) {
        var wrapped = 0
        var out: [(width: CGFloat, gap: CGFloat)] = []
        for width in [CGFloat(250), 300, 375, 402] {
            let probe = try await CostsSnapshot.frames(try await pane(opens: opens).environment(\.locale, us).padding(.horizontal, 16), width: width)
            let leave = try #require(probe.frame("pair.Leave.value")), driving = try #require(probe.frame("pair.Driving.value"))
            guard leave.height > driving.height * 1.4 else { continue }   // the zone fits on the time's line at this width: nothing to measure
            wrapped += 1
            let stops = try #require(probe.frame("pair.Stops.label"))
            out.append((width: width, gap: stops.minY - leave.maxY))
        }
        return (wrapped: wrapped, gaps: out)
    }

    @Test func theTripScreensPaneKeepsTheRowGapUnderATwoLineValue() async throws {
        let (wrapped, gaps) = try await gaps(false)
        #expect(wrapped > 0, "no width of 250 to 402 pt wrapped the zone: nothing was measured")
        for g in gaps { #expect(g.gap >= 7.5, "\(g.width) pt: the second row starts \(g.gap) pt under the first row's two-line value (the kit's gap is 8)") }
    }

    @Test func summarysDayCardKeepsItToo() async throws {
        let (wrapped, gaps) = try await gaps(true)
        #expect(wrapped > 0, "no width of 250 to 402 pt wrapped the zone: nothing was measured")
        for g in gaps { #expect(g.gap >= 7.5, "\(g.width) pt: Summary's card starts the second row \(g.gap) pt under the first row's two-line value (the kit's gap is 8)") }
    }
}
