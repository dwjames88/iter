import Foundation
import SwiftUI
import Testing
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

// The trip screen's day block, measured (see `TripScreenLayoutTests.swift` for how): what a day with no photo stop draws.

@MainActor @Suite("Trip screen: the day block, measured", .serialized) struct TripDayBlockTests {
    // MARK: The day block (DESIGN 551: a day with no photo stop has neither the bar nor the Moon)

    @Test func aDayWithNoPhotoStopDrawsNeitherTheLightBarNorTheMoon() async throws {
        let f = try PanelFixture()
        let opened = try #require(await TimelineLive.montana(f, day: 1))
        let p = try await TripScreenFrames.probe(f, opened.id, width: 402)
        #expect(p.frame("day.lightBar") == nil, "Montana's Sunday has no photo stop and draws a light bar at \(String(describing: p.frame("day.lightBar")))")
        #expect(p.frame("day.pair.Moon.value") == nil, "and a Moon pair")
        #expect(p.frame("day.moonCaption") == nil, "nor the Moon's caption under it")
        // What is left keeps its columns: the Day pane's Leave, Arrive, Driving and Distance on four, Stops under Leave on its second row.
        let leave = try #require(p.frame("day.pair.Leave.value")), driving = try #require(p.frame("day.pair.Driving.value")), stops = try #require(p.frame("day.pair.Stops.value"))
        #expect(leave.minY == driving.minY && leave.minX < driving.minX && stops.minY > leave.minY && stops.minX == leave.minX, "\(leave) \(driving) \(stops)")
    }

    @Test func aDayWithAPhotoStopKeepsTheBarAndTheMoon() async throws {
        let f = try PanelFixture()
        let id = try await TripScreenFrames.canyon(f)
        let model = f.models.buildModel(for: id)
        model.selectDay(0)
        let p = try await TripScreenFrames.probe(f, id, width: 402)
        #expect(p.frame("day.lightBar") != nil, "Tuesday has Horseshoe Bend, a photo stop: the light bar stays")
        #expect(p.frame("day.moonCaption") != nil && p.frame("day.pair.Moon.value") == nil, "and the Moon, now a caption under the bar and no longer a pair")
    }
}
