import Foundation
import SwiftUI
import Testing
@testable import IterFeatures
import IterModel
@testable import IterScreens

/// The Mac's content column pages (DESIGN 1.4, REVIEW-12 section C): the trip's overview and a day's page. Their values are read here; the Mac pictures are
/// `m3-overview-380` and `m3-day-380`, drawn offscreen at the column's width (a map and glass do not draw offscreen; the column is opaque, so what is drawn is what the column shows).
@MainActor
@Suite("Column pages", .serialized, .timeLimit(.minutes(8))) struct ColumnPagesTests {
    let us = Locale(identifier: "en_US")

    /// Canyon Country settled, with its cost model's figures worked out and a vehicle in the Garage (so Fuel, Your price and the Day totals are on screen).
    private func settledTrip() async throws -> (PanelFixture, UUID) {
        let f = try PanelFixture()
        let store = try #require(f.container.costsStore)
        for (index, garage) in CostsPreviewData.montana().seed.vehicles.enumerated() {
            store.saveVehicle(garage.vehicle, makeDefault: index == 0, actionName: "Add Vehicle", undoManager: nil)
        }
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry).id
        f.models.showsCosts(for: id)
        let costs = try #require(f.models.costsModel(for: id))
        #expect(await PanelFixture.wait(.seconds(60)) { costs.summary != nil }, "the cost model has worked the trip's figures out")
        return (f, id)
    }

    private func overview(_ f: PanelFixture, _ id: UUID) throws -> TripSummaryView {
        let costs = try #require(f.models.costsModel(for: id)), summary = try #require(costs.summary)
        return TripSummaryView(summary, schedule: f.models.buildModel(for: id).dayFacts, deviceZone: f.models.deviceZone, today: f.models.library.today,
                               onChooseVehicle: {}, onSetBasis: { costs.setBasis($0, customText: $1) }, onCommitPrice: { costs.setYourPrice($0) }, onUseAverages: {},
                               onSelectDay: { _ in }, onAddLodgingPrice: { _ in }, style: .overview)
    }

    // MARK: Values

    @Test func theOverviewOpensWithTheTripsTotalsAndHasARowForEachDay() async throws {
        let (f, id) = try await settledTrip()
        defer { f.navigator.closeTrip() }
        let view = try overview(f, id)
        #expect(view.totalsFacts.map(\.label) == [CostsWords.distance, CostsWords.driving, CostsWords.fuel, CostsWords.lodging, CostsWords.total])
        let days = try #require(f.canyonCountry).dayCount
        #expect(view.panes.count == days, "one row for each of the trip's days")
        let figures = view.panes.map { OverviewDayRow(values: $0.values(locale: us), select: {}).figures }
        #expect(figures.allSatisfy { $0.contains(" · ") }, "each row says its distance, its driving and its total: \(figures)")
    }

    @Test func aDayRowIsTheDayPanesOwnTitleRouteAndThreeFigures() async throws {
        let (f, id) = try await settledTrip()
        defer { f.navigator.closeTrip() }
        let pane = try #require(try overview(f, id).panes.first)
        let values = pane.values(locale: us)
        let row = OverviewDayRow(values: values, select: {})
        #expect(values.title.hasPrefix("Day 1"), "\(values.title)")
        let wanted = [CostsWords.distance, CostsWords.driving, CostsWords.dayTotal].compactMap { label in values.facts.first { $0.label == label }?.value }
        #expect(row.figures == wanted.joined(separator: " · "), "the figures are the pane's, in that order")
        #expect(wanted.count == 3, "distance, driving and the day's total: \(wanted)")
    }

    @Test func withNoCostModelADayRowHasTheScheduleAndNoMoney() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        defer { f.navigator.closeTrip() }
        let id = try #require(f.canyonCountry).id
        let build = f.models.buildModel(for: id)
        let pane = try #require(TripView.dayPane(day: 0, build: build, costs: nil, deviceZone: f.models.deviceZone, today: f.models.library.today, locale: us))
        let values = pane.values(locale: us)
        let row = OverviewDayRow(values: values, select: {})
        #expect(!row.figures.contains("$") && !values.facts.contains { $0.label == CostsWords.fuel || $0.label == CostsWords.lodging || $0.label == CostsWords.dayTotal },
                "no fuel, lodging or total with no store: \(row.figures)")
        #expect(row.figures.contains(" mi") || row.figures.contains("–"), "the schedule's own distance: \(row.figures)")
    }

    @Test func theDayPageReadsTheSelectedDayAndNoOtherOne() async throws {
        let (f, id) = try await settledTrip()
        defer { f.navigator.closeTrip() }
        let build = f.models.buildModel(for: id)
        build.selectDay(2)
        #expect(DayPage(models: f.models, tripID: id).dayHeader?.index == 2)
        build.selectDay(0)
        #expect(DayPage(models: f.models, tripID: id).dayHeader?.index == 0)
    }

    // MARK: Pictures

    #if os(macOS)
    @Test func m3OverviewAtTheColumnsWidth() async throws {
        let (f, id) = try await settledTrip()
        defer { f.navigator.closeTrip() }
        try await PanelSnapshot.assertMatches(TripOverviewPage(models: f.models, tripID: id, onSelectDay: { _ in }).background(Color(nsColor: .windowBackgroundColor)),
                                              name: "m3-overview-380", size: CGSize(width: 380, height: 1500), variants: [.light, .dark])
    }

    @Test func m3DayPageAtTheColumnsWidth() async throws {
        let (f, id) = try await settledTrip()
        defer { f.navigator.closeTrip() }
        f.models.buildModel(for: id).selectDay(1)
        try await PanelSnapshot.assertMatches(DayPage(models: f.models, tripID: id).background(Color(nsColor: .windowBackgroundColor)),
                                              name: "m3-day-380", size: CGSize(width: 380, height: 1500), variants: [.light, .dark])
    }
    #endif
}
