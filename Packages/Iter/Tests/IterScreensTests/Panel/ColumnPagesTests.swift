import Foundation
import SwiftUI
import Testing
import IterCosts
@testable import IterFeatures
import IterModel
import IterUI
@testable import IterScreens

/// The Mac's content column pages (DESIGN 1.4, REVIEW-12 section C): the trip's overview and a day's page. Their values are read here; the Mac pictures are
/// `m3-overview-380` and `m3-day-380`, drawn offscreen at the column's width (a map and glass do not draw offscreen; the column is opaque, so what is drawn is what the column shows).
/// The day page's title and its fallback, the Add Price under Totals' Fuel dash and the Vehicle row's pop-up are read here too.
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

    private func overview(_ f: PanelFixture, _ id: UUID, addFuelPrice: (() -> Void)? = nil) throws -> TripSummaryView {
        let costs = try #require(f.models.costsModel(for: id)), summary = try #require(costs.summary)
        return TripSummaryView(summary, schedule: f.models.buildModel(for: id).dayFacts, deviceZone: f.models.deviceZone, today: f.models.library.today,
                               onChooseVehicle: {}, onSetBasis: { costs.setBasis($0, customText: $1) }, onCommitPrice: { costs.setYourPrice($0) }, onUseAverages: {},
                               onSelectDay: { _ in }, onAddLodgingPrice: { _ in }, style: .overview, onAddFuelPrice: addFuelPrice)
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

    // MARK: The day's title

    /// The day page names its day once, in the face of the overview's trip name: "Day 2 · Wednesday, December 9" on one line, and where that does not fit the Day pane's own
    /// "Day 2 · Wed, Dec 9", whole on one line (never wrapped, never cut). At the column's width a long month and weekday ("Wednesday, September 30") do not fit.
    @Test func theDayTitleFallsBackToTheShortFormWhereTheLongOneDoesNotFit() async throws {
        let long = "Day 12 · Wednesday, September 30", short = "Day 12 · Wed, Sep 30", spoken = "Day 12, Wednesday, September 30"
        let wide = try await CostsSnapshot.frames(DayPageTitle(long: long, short: short, spoken: spoken), width: 640)
        #expect(wide.frame("day.title.long") != nil && wide.frame("day.title.short") == nil, "room for the long form: \(wide.frames.keys.sorted())")
        let column = 380 - 2 * PanelMetrics.margin
        let narrow = try await CostsSnapshot.frames(DayPageTitle(long: long, short: short, spoken: spoken), width: column)
        let form = try #require(narrow.frame("day.title.short"), "the short form in the column: \(narrow.frames.keys.sorted())")
        #expect(narrow.frame("day.title.long") == nil)
        #expect(form.width <= column, "the short form is whole in the column's width: \(form.width) of \(column)")
        let oneLine = try #require(wide.frame("day.title.long")).height
        #expect(abs(form.height - oneLine) < 1, "one line, not wrapped: \(form.height) against \(oneLine)")
    }

    @Test func theDayPageDrawsItsTitleOnceAboveTheDayPane() async throws {
        let (f, id) = try await settledTrip()
        defer { f.navigator.closeTrip() }
        f.models.buildModel(for: id).selectDay(1)
        let p = try await CostsSnapshot.frames(DayPage(models: f.models, tripID: id), width: 380, height: 1500)
        let titles = p.names(withPrefix: "day.title.")
        #expect(titles.count == 1, "one title, long or short: \(titles)")
        let titleName = try #require(titles.first)
        let title = try #require(p.frame(titleName))
        let pane = try #require(p.frame("trip.dayPane"))
        #expect(title.maxY <= pane.minY + 4 && pane.minY - title.maxY < 12, "the pane (its route line first) sits directly under the title: \(title) \(pane)")
        #expect(title.minX == pane.minX, "the same left edge")
        let values = try #require(TripView.dayPane(day: 1, build: f.models.buildModel(for: id), costs: f.models.costsModel(for: id), deviceZone: f.models.deviceZone,
                                                   today: f.models.library.today, locale: us)).values(locale: us)
        #expect(values.title.hasPrefix("Day 2 · "), "the pane's own title is the short form the fallback reads: \(values.title)")
    }

    /// The Day pane draws its title unless it is told not to: every other place that draws it (the trip's page on the phone, the Summary level, the pictures) is as it was.
    @Test func theDayPaneDrawsItsTitleUnlessToldNotTo() async throws {
        let (f, id) = try await settledTrip()
        defer { f.navigator.closeTrip() }
        let pane = try #require(TripView.dayPane(day: 0, build: f.models.buildModel(for: id), costs: f.models.costsModel(for: id), deviceZone: f.models.deviceZone,
                                                 today: f.models.library.today, locale: us))
        #expect(pane.showsTitle)
    }

    // MARK: Add Price under Fuel's dash

    /// Where Fuel reads a dash because a price is missing, the Totals box offers Add Price under it, as a day's drive does; with the dash gone or no way to answer it, no caption.
    @Test func fuelsDashInTheTotalsOffersAddPriceWhereAPriceIsMissing() async throws {
        let (f, id) = try await settledTrip()
        defer { f.navigator.closeTrip() }
        let costs = try #require(f.models.costsModel(for: id))
        #expect(costs.summary?.totals.fuel == CostsText.unknown, "Canyon Country has a vehicle and no price for gas: \(String(describing: costs.summary?.totals.fuel))")
        #expect(TripOverviewPage.fuelNeedsPrice(costs))
        let fuel = try #require(try overview(f, id, addFuelPrice: {}).totalsFacts.first { $0.label == CostsWords.fuel })
        #expect(fuel.value == CostsText.unknown && fuel.caption == CostsWords.addPrice && fuel.captionIsAction, "\(fuel)")
        let silent = try #require(try overview(f, id).totalsFacts.first { $0.label == CostsWords.fuel })
        #expect(silent.caption == nil && !silent.captionIsAction, "with nothing to answer it, a dash alone")
        costs.setYourPrice("3.50")
        #expect(await PanelFixture.wait(.seconds(60)) { costs.summary?.totals.fuel != CostsText.unknown }, "a price gives Fuel its figure")
        #expect(!TripOverviewPage.fuelNeedsPrice(costs))
        let priced = try #require(try overview(f, id, addFuelPrice: {}).totalsFacts.first { $0.label == CostsWords.fuel })
        #expect(priced.caption == nil && !priced.captionIsAction, "no Add Price under a figure: \(priced)")
    }

    // MARK: The Vehicle row's pop-up

    #if os(macOS)   // Mac only: `TripVehiclePopover` is presented only by the Mac's content column (Mac/Sources/Shell2/ContentColumn.swift); if an iPad surface ever presents it, this guard comes off and the pop-up must meet the touch size.
    /// The pop-up holds the Garage's vehicles as the chooser's rows with the trip's marked, then a divider and Manage Vehicles… under them.
    @Test func theVehiclePopupHoldsTheGaragesVehiclesTheTripsMarkedAndManageVehicles() async throws {
        let (f, id) = try await settledTrip()
        defer { f.navigator.closeTrip() }
        let costs = try #require(f.models.costsModel(for: id))
        let rows = try #require(f.models.garageModel()).chooserRows
        #expect(rows.contains { $0.id == costs.inputs?.vehicle?.id }, "the trip's vehicle is one of the Garage's rows: \(rows.map(\.title))")
        let p = try await CostsSnapshot.frames(TripVehiclePopover(models: f.models, tripID: id, costs: costs), width: TripVehiclePopover.width, height: 600)
        #expect(p.names(withPrefix: "chooser.row.").filter { $0.hasSuffix(".check") }.count == 1, "the trip's vehicle is marked, once: \(p.names(withPrefix: "chooser.row."))")
        for index in rows.indices { #expect(p.frame("chooser.row.\(index)") != nil, "a row for \(rows[index].title)") }
        let last = try #require(p.frame("chooser.row.\(rows.count - 1)")), manage = try #require(p.frame("vehicle.manage"))
        #expect(manage.minY >= last.maxY, "Manage Vehicles… under the last row: \(manage) \(last)")
        #expect(manage.height >= IterSize.hitTargetPlatform, "a target of the platform's size")
    }
    #endif

    /// A choice in the pop-up is the standalone chooser's: the trip's vehicle written at once, one undo step ("Change Vehicle", the grade cleared with it), one Undo puts it back.
    @Test func choosingInTheVehiclePopupIsOneUndoStep() throws {
        let undo = UndoManager()
        undo.groupsByEvent = false
        let sample = CostsSettingsSample.twoVehicles(undoManager: undo)
        let leaf = try #require(sample.garage().chooserRows.last?.id)
        sample.store.setTripCosts(TripCostFields(fuelGrade: .premium), for: sample.tripID, actionName: CostsWords.changeVehicle, undoManager: nil)
        sample.costs.refresh()
        let before = sample.store.tripCosts(sample.tripID)
        undo.beginUndoGrouping()
        TripVehiclePopover.choose(leaf, on: sample.costs)
        undo.endUndoGrouping()
        #expect(sample.store.tripCosts(sample.tripID).vehicleID == leaf && sample.store.tripCosts(sample.tripID).fuelGrade == nil)
        #expect(sample.costs.inputs?.vehicle?.id == leaf, "the mark follows at once")
        #expect(undo.undoActionName == CostsWords.changeVehicle)
        undo.undo()
        #expect(sample.store.tripCosts(sample.tripID) == before, "one Undo puts the vehicle and the grade back")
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
                                              name: "m3-day-380", size: CGSize(width: 380, height: 1500), variants: [.light, .dark, .clock24])
    }
    #endif
}
