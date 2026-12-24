import Foundation
import SwiftUI
import Testing
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

// DESIGN 2.5 Header (546): "Trailing, in this order: Trip Settings, a bordered capsule with slider.horizontal.3 and the words, never the symbol alone; Start Trip,
// prominent, when the trip's first day is today or tomorrow. The name is never shortened to make room for a button: while Start Trip shows, Trip Settings moves
// to the start of the readiness line's row as a labelled button (44 pt on iOS), and the name line is measured at 375 and 402 pt with the longest sample name
// ("Eastern Sierra Autumn")." Measured here with the frames `TripView` reports.

@MainActor @Suite("Placement: the trip's Trip Settings button (hand-in 2 4b)", .serialized) struct PlacementTripSettingsButtonTests {
    private func trip(_ f: PanelFixture, startsIn days: Int) async throws -> UUID {
        let library = f.container.library
        let start = f.models.library.today.adding(days: days)
        let record = library.trips.create(name: "Eastern Sierra Autumn", startDay: start, dayCount: 2)
        let build = f.models.buildModel(for: record.id)
        build.open()
        var turns = 0
        while build.header == nil && turns < 200_000 { await Task.yield(); turns += 1 }
        #expect(build.header != nil)
        return record.id
    }

    private func overlaps(_ a: CGRect, _ b: CGRect) -> Bool { a.insetBy(dx: 0.5, dy: 0.5).intersects(b.insetBy(dx: 0.5, dy: 0.5)) }

    @Test(arguments: [CGFloat(375), 402]) func theNameIsWholeAndNoButtonCoversItWithoutStartTrip(width: CGFloat) async throws {
        let f = try PanelFixture()
        let id = try await trip(f, startsIn: 30)
        let p = try await TripScreenFrames.probe(f, id, width: width)
        let roomy = try await TripScreenFrames.probe(f, id, width: 2_400)
        let name = try #require(p.frame("header.name")), natural = try #require(roomy.frame("header.name"))
        let button = try #require(p.frame("header.tripSettings"), "\(p.frames.keys.sorted())")
        #expect(abs(name.height - natural.height) < 0.5, "the name takes one line, whole: \(name) against \(natural)")
        #expect(!overlaps(name, button), "no button covers the name: name \(name), button \(button)")
        #expect(p.frame("header.startTrip") == nil, "the trip starts in a month")
        #expect(button.maxY <= (try #require(p.frame("header.pair.Dates.value"))).minY, "the button is in the header, over the pairs")
        #expect(button.height >= IterSize.hitTargetPlatform - 0.5, "its target is the platform's: \(button.height)")
    }

    @Test(arguments: [CGFloat(375), 402]) func withStartTripTripSettingsLeadsTheReadinessRow(width: CGFloat) async throws {
        let f = try PanelFixture()
        let id = try await trip(f, startsIn: 1)
        let p = try await TripScreenFrames.probe(f, id, width: width)
        let roomy = try await TripScreenFrames.probe(f, id, width: 2_400)
        let name = try #require(p.frame("header.name")), natural = try #require(roomy.frame("header.name"))
        let start = try #require(p.frame("header.startTrip"), "\(p.frames.keys.sorted())")
        let settings = try #require(p.frame("header.tripSettings")), row = try #require(p.frame("trip.readinessRow")), readiness = try #require(p.frame("trip.readiness"))
        #expect(abs(name.height - natural.height) < 0.5, "the name is never shortened for a button: \(name) against \(natural)")
        #expect(!overlaps(name, start) && !overlaps(name, settings), "no button covers the name")
        #expect(row.contains(settings.insetBy(dx: 0.5, dy: 0.5)) && settings.minX <= readiness.minX, "Trip Settings is the first thing in the readiness row: \(settings) in \(row), the line at \(readiness)")
        #expect(settings.minY >= start.maxY - 0.5 || settings.minX >= start.maxX, "not on Start Trip's line")
        #expect(settings.height >= IterSize.hitTargetPlatform - 0.5, "labelled and 44 pt on iOS: \(settings.height)")
    }

    @Test func theButtonIsDrawnOnlyWhereTripSettingsCanOpen() async throws {
        let f = try PanelFixture()
        let id = try await trip(f, startsIn: 30)
        f.navigator.hasCostsStore = false
        let p = try await TripScreenFrames.probe(f, id, width: 402)
        #expect(p.frame("header.tripSettings") == nil && p.frame("header.name") != nil, "no store, no button: \(p.frames.keys.sorted())")
    }
}
