import Foundation
import SwiftUI
import Testing
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

// TC8 item 4a: the header's second pair is Days, "4 · 3 nights", where the trip has a costs model (DESIGN 2.5 Header: "Days replaces Stops; tapping Days pushes
// Summary"). Its tap is wired behind a closure the host gives when Summary can be pushed; until then it is a plain pair.

@MainActor @Suite("Placement: the header's Days pair (item 4a)", .serialized) struct PlacementHeaderDaysTests {
    private let us = TimelineLines.us

    @Test func canyonCountryReadsFourDaysThreeNightsAndItsDistanceIsTheModels() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry).id
        let header = try #require(f.models.buildModel(for: id).header)
        let model = try #require(f.models.costsModel(for: id))
        let costs = try #require(model.header)
        let facts = TripView.headerFacts(header, costsHeader: costs, isLoadingDrives: false, today: f.models.library.today, locale: us, opensSummary: false)
        #expect(facts.map(\.label) == ["Dates", "Days", "Driving", "Distance"], "Days replaces Stops: \(facts.map(\.label))")
        #expect(facts[1].value == "4 · 3 nights", "\(facts[1])")
        #expect(facts[3].value == costs.distance && costs.distance == "432.7 mi", "acceptance 12: the header's Distance is the model's: \(facts[3]) against \(costs.distance)")
    }

    @Test func montanaReadsTwoDaysOneNight() async throws {
        let f = try PanelFixture()
        let opened = try #require(await TimelineLive.montana(f, day: 1))
        let header = try #require(opened.model.header)
        let model = try #require(f.models.costsModel(for: opened.id))
        let costs = try #require(model.header)
        let facts = TripView.headerFacts(header, costsHeader: costs, isLoadingDrives: false, today: f.models.library.today, locale: us, opensSummary: false)
        #expect(facts[1].label == "Days" && facts[1].value == "2 · 1 night", "\(facts[1])")
        #expect(facts[3].value == costs.distance && costs.distance == "501.2 mi", "\(facts[3]) against \(costs.distance)")
    }

    @Test func daysIsTheOnePairThatOpensSummaryAndOnlyWhenTheHostCanPushIt() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry).id
        let header = try #require(f.models.buildModel(for: id).header)
        let costs = try #require(f.models.costsModel(for: id)?.header)
        let plain = TripView.headerFacts(header, costsHeader: costs, isLoadingDrives: false, today: f.models.library.today, locale: us, opensSummary: false)
        #expect(plain.allSatisfy { !$0.isTappable }, "no way to Summary yet: a plain pair, not a dead button")
        let opens = TripView.headerFacts(header, costsHeader: costs, isLoadingDrives: false, today: f.models.library.today, locale: us, opensSummary: true)
        #expect(opens.map(\.isTappable) == [false, true, false, false], "\(opens.map { ($0.label, $0.isTappable) })")
    }

    @Test func withNoCostModelTheHeaderKeepsItsStops() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry).id
        let header = try #require(f.models.buildModel(for: id).header)
        let facts = TripView.headerFacts(header, costsHeader: nil, isLoadingDrives: false, today: f.models.library.today, locale: us, opensSummary: true)
        #expect(facts.map(\.label) == ["Dates", "Stops", "Driving", "Distance"] && facts[1].value == "9" && facts.allSatisfy { !$0.isTappable }, "\(facts)")
    }

    @Test func theDaysPairIsDrawnWhereStopsWas() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry).id
        let p = try await TripScreenFrames.probe(f, id, width: 402)
        #expect(p.frame("header.pair.Days.value") != nil && p.frame("header.pair.Stops.value") == nil, "\(p.frames.keys.sorted())")
    }
}
