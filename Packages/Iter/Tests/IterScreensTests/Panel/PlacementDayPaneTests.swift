import Foundation
import SwiftUI
import Testing
import IterModel
import IterUI
@testable import IterFeatures
@testable import IterScreens

// TC8 items 2 and 2b: the Day pane in place of the day title, and the Moon caption under the light bar (DESIGN 2.5: "Day pane: Replaces the day title";
// "Light bar: A day with no Photo stop has neither; under the bar's labels, trailing, the day's Moon, "Moon 4%"").

@MainActor @Suite("Placement: the Day pane (item 2)", .serialized) struct PlacementDayPaneTests {
    private let us = TimelineLines.us

    private func fact(_ v: DayPaneValues, _ label: String) -> FactPairs.Fact? { v.facts.first { $0.label == label } }

    /// A pair's value as plain text: the clock and the units are joined by no-break spaces.
    private func text(_ v: DayPaneValues, _ label: String) -> String? { fact(v, label).map { TimelineLines.plain($0.value) } }

    private func dayHeader(_ build: BuildModel, _ day: Int) -> BuildDayHeader? {
        build.rows.lazy.compactMap { row -> BuildDayHeader? in if case .dayHeader(let h) = row.kind, h.index == day { h } else { nil } }.first
    }

    @Test func canyonCountrysThursdayReadsAsAcceptance10() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry).id
        let build = f.models.buildModel(for: id)
        let pane = try #require(TripView.dayPane(day: 2, build: build, costs: f.models.costsModel(for: id), deviceZone: PanelFixture.denver, today: f.models.library.today, locale: us),
                                "the Day pane is made from the day's schedule facts and the model's costs")
        let v = pane.values(locale: us)
        #expect(v.title.hasPrefix("Day 3 · Thu"), "\(v.title)")
        #expect(v.route == "Lodging in Moab → Delicate Arch", "\(String(describing: v.route))")
        #expect(text(v, "Leave") == "6:08 AM", "\(v.facts)")
        #expect(v.facts.first { $0.label.hasPrefix("Arrive") }.map { TimelineLines.plain($0.value) } == "2:54 PM", "\(v.facts)")
        #expect(text(v, "Driving") == "1 h 35 min" && text(v, "Distance") == "68.8 mi" && text(v, "Stops") == "2", "\(v.facts)")
        #expect(["Fuel", "Lodging", "Day total"].allSatisfy { text(v, $0) == "–" }, "no vehicle and nothing priced: \(v.facts)")
        let flags = v.flags.map(\.title)
        #expect(flags.contains("No place to stay") && flags.contains("Drives estimated"), "\(flags)")
    }

    @Test func theMoonIsACaptionUnderTheBarAndNoLongerAPair() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry).id
        let build = f.models.buildModel(for: id)
        build.selectDay(2)
        let d = try #require(dayHeader(build, 2))
        #expect(TripView.moonCaption(d, hasPhotoStop: true, locale: us) == "Moon 4%")
        #expect(TripView.moonCaption(d, hasPhotoStop: false, locale: us) == nil, "a day with no Photo stop has no Moon")
        let p = try await TripScreenFrames.probe(f, id, width: 402)
        let bar = try #require(p.frame("day.lightBar")), caption = try #require(p.frame("day.moonCaption"), "\(p.frames.keys.sorted())")
        #expect(caption.minY >= bar.maxY - 1 && abs(caption.maxX - bar.maxX) <= 1, "under the bar, trailing: bar \(bar), caption \(caption)")
        #expect(p.frame("day.pair.Moon.value") == nil, "it was a pair of the day title; the pane has no such pair")
        #expect(try #require(p.frame("trip.dayPane")).maxY <= bar.minY, "the pane sits above the bar")
    }

    @Test func theDayPaneReplacesTheDayTitleAndKeepsItsPairsInFourColumns() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry).id
        f.models.buildModel(for: id).selectDay(2)
        let p = try await TripScreenFrames.probe(f, id, width: 402)
        let columns = try ["Leave", "Arrive", "Driving", "Distance"].map { try #require(p.frame("day.pair.\($0).value"), "\($0): \(p.frames.keys.sorted())") }
        #expect(Set(columns.map { $0.minY.rounded() }).count == 1 && Set(columns.map { $0.minX.rounded() }).count == 4, "\(columns)")
        let second = try ["Stops", "Fuel", "Lodging", "Day total"].map { try #require(p.frame("day.pair.\($0).value"), "\($0)") }
        #expect(Set(second.map { $0.minY.rounded() }).count == 1 && second[0].minY > columns[0].minY, "the second row is under the first")
    }

    @Test func montanasSundayReadsAsAcceptance11AndDrawsNeitherBarNorMoon() async throws {
        let f = try PanelFixture()
        let opened = try #require(await TimelineLive.montana(f, day: 1))
        let pane = try #require(TripView.dayPane(day: 1, build: opened.model, costs: f.models.costsModel(for: opened.id), deviceZone: PanelFixture.denver, today: f.models.library.today, locale: us))
        let v = pane.values(locale: us)
        #expect(v.title.hasPrefix("Day 2 · Sun"), "\(v.title)")
        #expect(v.route == "Lodge at Whitefish Lake → Spokane", "\(String(describing: v.route))")
        #expect(text(v, "Leave") == "8:00 AM", "\(v.facts)")
        #expect(text(v, "Arrive about") == "12:18 PM PDT", "\(v.facts)")
        #expect(text(v, "Driving") == "5 h 3 min" && text(v, "Distance") == "267.8 mi", "\(v.facts)")
        #expect(text(v, "Stops") == "3" && fact(v, "Stops").flatMap(\.caption).map(TimelineLines.plain) == "1 skipped", "\(v.facts)")
        #expect(v.gasLine == nil, "one source, or none, so no Gas price line")
        let p = try await TripScreenFrames.probe(f, opened.id, width: 402)
        #expect(p.frame("trip.dayPane") != nil && p.frame("day.lightBar") == nil && p.frame("day.moonCaption") == nil, "\(p.frames.keys.sorted())")
    }

    @Test func driveStillBeingWorkedOutReadDashes() async throws {
        // DESIGN 2.5 States: while a drive is worked out, Driving, Distance, Fuel and Day total are "–".
        let f = try PanelFixture()
        let model = try #require(f.stallDrives())
        let id = try #require(f.canyonCountry).id
        _ = f.models.buildModel(for: id)
        model.open()
        var turns = 0
        while model.rows.isEmpty && turns < 200_000 { await Task.yield(); turns += 1 }
        #expect(model.isLoadingDrives)
        let pane = try #require(TripView.dayPane(day: 2, build: model, costs: f.models.costsModel(for: id), deviceZone: PanelFixture.denver, today: f.models.library.today, locale: us))
        let v = pane.values(locale: us)
        #expect(["Driving", "Distance", "Fuel", "Day total"].allSatisfy { text(v, $0) == "–" }, "\(v.facts)")
    }
}
