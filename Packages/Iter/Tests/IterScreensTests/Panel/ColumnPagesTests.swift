import Foundation
import SwiftUI
import Testing
import Vision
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

    #if os(macOS)
    /// The lines a page draws at the column's width, read from its picture (as `PlaceCardMoreTests` reads a card's).
    private func drawnLines(_ page: some View, height: CGFloat = 1_300) async throws -> [String] {
        let image = try await Snapshot.image(page.environment(\.locale, us), appearance: .light, size: CGSize(width: 380, height: height))
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    }
    #endif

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

    // MARK: A cost that is not known

    /// With no vehicle and no price on a stay, the overview draws no dash: Totals has Distance and Driving, and a day's line ends with its driving. The figures under them keep the model's dashes.
    @Test func withNoVehicleAndNoPricesTheOverviewDrawsNoDash() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        defer { f.navigator.closeTrip() }
        let id = try #require(f.canyonCountry).id
        f.models.showsCosts(for: id)
        let costs = try #require(f.models.costsModel(for: id))
        #expect(await PanelFixture.wait(.seconds(60)) { costs.summary != nil })
        let view = try overview(f, id)
        #expect(view.totalsFacts.map(\.value).filter { $0 == CostsText.unknown }.count == 3, "the model has Fuel, Lodging and Total as dashes: \(view.totalsFacts)")
        #expect(view.drawnTotals.map(\.label) == [CostsWords.distance, CostsWords.driving] && !view.drawnTotals.contains { $0.value == CostsText.unknown }, "\(view.drawnTotals)")
        let rows = view.panes.map { OverviewDayRow(values: $0.values(locale: us), select: {}) }
        #expect(rows.count == 4 && rows.allSatisfy { $0.figures.hasSuffix(CostsText.unknown) }, "the pane's own figures end in the day's dash: \(rows.map(\.figures))")
        #expect(rows.allSatisfy { !$0.drawnFigures.contains(CostsText.unknown) && $0.drawnFigures.contains(" mi · ") }, "\(rows.map(\.drawnFigures))")
        #if os(macOS)
        let isDash: (String) -> Bool = { line in ["–", "—", "-"].contains { line == $0 || line.hasSuffix(" \($0)") || line.hasSuffix("·\($0)") } }
        // Vision reads a dash that ends a line, as a day's did; one standing alone, as Totals' did, it can pass over, so those are read from the values above.
        let page = try await drawnLines(TripOverviewPage(models: f.models, tripID: id, onSelectDay: { _ in }))
        #expect(page.contains { $0.contains("432.7 mi") } && !page.contains(where: isDash), "no line of the page is a dash or ends in one: \(page)")
        let old = try await drawnLines(VStack { ForEach(rows, id: \.values.dayIndex) { Text($0.figures) } })
        #expect(old.contains(where: isDash), "the reading does find a dash where one is drawn: \(old)")
        #endif
    }

    /// A known cost is drawn, and a row in the column is at most 58 pt with its hairline.
    @Test func aKnownCostIsDrawnAndADayRowIsAtMost58High() async throws {
        let (f, id) = try await settledTrip()
        defer { f.navigator.closeTrip() }
        let costs = try #require(f.models.costsModel(for: id))
        costs.setYourPrice("3.50")
        #expect(await PanelFixture.wait(.seconds(60)) { costs.summary?.totals.fuel != CostsText.unknown })
        let fuel = try #require(try overview(f, id).drawnTotals.first { $0.label == CostsWords.fuel })
        #expect(fuel.value.hasPrefix("$") && fuel.caption == nil, "\(fuel)")
        #if os(macOS)
        let p = try await CostsSnapshot.frames(TripOverviewPage(models: f.models, tripID: id, onSelectDay: { _ in }), width: 380, height: 1500)
        let first = try #require(p.frame("overview.day.0")), second = try #require(p.frame("overview.day.1"))
        #expect(second.minY - first.minY <= 58, "the pitch of the rows: \(first) \(second)")
        // The days stand in a box as the page's other sections do: a row reaches the box's sides, the first and the last stand on its padding.
        let box = try #require(p.frame("overview.days")), last = try #require(p.names(withPrefix: "overview.day.").compactMap { p.frame($0) }.max { $0.maxY < $1.maxY })
        #expect(abs(box.width - (380 - 2 * PanelMetrics.margin)) < 0.5 && abs(first.minX - box.minX) < 0.5 && abs(first.maxX - box.maxX) < 0.5, "\(first) in \(box)")
        #expect(abs(first.minY - box.minY - IterModuleMetrics.padding) < 0.5 && abs(box.maxY - last.maxY - IterModuleMetrics.padding) < 0.5, "\(first) and \(last) in \(box)")
        #endif
    }

    // MARK: Vehicle and Price, even above and below

    /// The overview's box: what is in it starts and ends on the box's own padding, whether its last row is the price's or the sources', and a vehicle on two lines clears the divider under it.
    @Test func theVehicleBoxIsEvenAndTheVehicleClearsItsDivider() async throws {
        for (sample, last) in [(CostsPreviewValues.montana, "summary.sources"), (CostsPreviewValues.noVehicle, "field.box")] {
            let values = try #require(sample.summary)
            func box(even: Bool) async throws -> (frames: LayoutProbe, height: CGFloat) {
                let view = SummaryVehicleAndPrice(values: values, onChooseVehicle: {}, onSetBasis: { _, _ in .saved }, onCommitPrice: { _ in .saved }, onUseAverages: {}, onUseLastPrice: nil,
                                                  evenEdges: even).fixedSize(horizontal: false, vertical: true).iterProbe("all")
                let p = try await CostsSnapshot.frames(view, width: 332)   // the box's content in the column
                return (p, try #require(p.frame("all")).height)
            }
            let (p, height) = try await box(even: true), all = try #require(p.frame("all"))
            let vehicle = try #require(p.frame("summary.vehicle")), end = try #require(p.frame(last))
            #expect(abs(vehicle.minY - all.minY) < 0.5 && abs(all.maxY - end.maxY) < (last == "summary.sources" ? 0.5 : 1.5), "\(last): \(vehicle) and \(end) in \(all)")
            if let lines = p.names(withPrefix: "summary.vehicleLine.").last.flatMap({ p.frame($0) }), let economy = p.frame("summary.economyRow") {
                #expect(economy.minY - IterSpace.sm - lines.maxY >= 6, "the vehicle's last line clears the divider: \(lines) \(economy)")
            }
            #expect(abs(try await box(even: false).height - height) < 0.5, "the space moved, it did not grow")
        }
    }

    // MARK: Lodging, one row per stay

    /// "Lodging in Page", its nights beside it and Add Price at the trailing edge, on one row a target high; no Total while a stay has no price, and it is back, on the same edge, when each has one.
    @Test func aStayOnTheOverviewIsOneRowAndTheTotalIsThereOnlyWhenKnown() async throws {
        #expect(SummaryLodging.nameAndNights(LodgingRowValue(stopID: UUID(), title: "", line: "Inn · Annex · 2 nights", amount: "", note: nil, showsAddPrice: false, spoken: "")) == ("Inn · Annex", "2 nights"))
        for (sample, priced) in [(CostsPreviewValues.unpricedStay, false), (CostsPreviewValues.montana, true)] {
            let values = try #require(sample.summary)
            let view = SummaryLodging(values.lodging, total: values.lodgingTotal, totalSpoken: values.lodgingTotalSpoken, oneRow: true, onAddPrice: { _ in })
            #expect(view.showsTotal == priced && view.rows.map { SummaryLodging.nameAndNights($0).name } == ["Lodge at Whitefish Lake"])
            let p = try await CostsSnapshot.frames(view, width: 332)   // the box's content in the column
            let row = try #require(p.frame("lodging.row")), name = try #require(p.frame("lodging.name")), nights = try #require(p.frame("lodging.nights"))
            #expect(abs(row.height - IterSize.hitTargetPlatform) < 1 && nights.minX > name.maxX && abs(nights.midY - name.midY) < 4, "one row: \(row) \(name) \(nights)")
            #expect((p.frame("lodging.total") != nil) == priced && (p.frame("lodging.addPrice") == nil) == priced && (p.frame("lodging.amount") != nil) == priced)
            let trailing = try #require(p.frame(priced ? "lodging.amount" : "lodging.addPrice"))
            #expect(abs(trailing.maxX - 332) < 1 && trailing.minX > nights.maxX && row.insetBy(dx: -1, dy: -1).contains(trailing), "at the box's trailing edge, in the row: \(trailing) \(row)")
            if priced { #expect(abs(try #require(p.frame("lodging.total")).maxX - trailing.maxX) < 0.5) }
        }
    }

    #if os(macOS)
    /// By Leg's count and, open, its table's last column end where the boxes' contents end, and the table starts where they start.
    @Test func byLegEndsWhereTheBoxesContentsDo() async throws {
        let sample = CostsPreviewValues.montana, values = try #require(sample.summary), width: CGFloat = 380 - 2 * PanelMetrics.margin
        let page = TripSummaryView(values, schedule: sample.schedule, deviceZone: CostsPreviewValues.deviceZone, today: sample.today, onChooseVehicle: {}, onSetBasis: { _, _ in .saved },
                                   onCommitPrice: { _ in .saved }, onUseAverages: {}, onSelectDay: { _ in }, onAddLodgingPrice: { _ in }, byLegOpen: true, style: .overview)
        let p = try await CostsSnapshot.frames(page, width: width)
        let amount = try #require(p.frame("lodging.amount")), row = try #require(p.frame("summary.byLegRow"))
        #expect(abs(row.maxX - amount.maxX) <= 2, "\(row) \(amount)")
        let first = try #require(p.frame("stat.t.0")), last = try #require(p.frame("stat.t.3")), vehicle = try #require(p.frame("summary.vehicle"))
        #expect(abs(last.maxX - amount.maxX) <= 1 && abs(first.minX - vehicle.minX) <= 1, "\(first) and \(last), the boxes' contents being \(vehicle)")
    }
    #endif

    // MARK: About These Figures

    #if os(macOS)
    /// The fuel formula and the EIA and EPA credits are behind the page's last row, which opens closed: the closed page draws none of their words, the open one all of them.
    @Test func theFormulaAndTheCreditsAreDrawnOnlyWithAboutTheseFiguresOpen() async throws {
        let sample = CostsPreviewValues.montana, values = try #require(sample.summary)
        let words = ["Fuel = each leg", "Energy Information Administration", "FuelEconomy.gov"]
        #expect(words.allSatisfy { word in values.foot.contains { $0.contains(word) } }, "the model's foot has the three: \(values.foot)")
        func page(open: Bool) -> TripSummaryView {
            TripSummaryView(values, schedule: sample.schedule, deviceZone: CostsPreviewValues.deviceZone, today: sample.today, onChooseVehicle: {}, onSetBasis: { _, _ in .saved },
                            onCommitPrice: { _ in .saved }, onUseAverages: {}, onSelectDay: { _ in }, onAddLodgingPrice: { _ in }, figuresOpen: open, style: .overview)
        }
        let closed = try await drawnLines(page(open: false)), shown = try await drawnLines(page(open: true))
        #expect(closed.contains { $0.hasSuffix(CostsWords.aboutTheseFigures) } && !closed.contains { line in words.contains { line.contains($0) } || line.contains("Gallons") }, "closed: \(closed)")
        #expect(shown.contains { $0.hasSuffix(CostsWords.aboutTheseFigures) } && words.allSatisfy { word in shown.contains { $0.contains(word) } }, "open: \(shown)")
        for total in ["$48.64", "$189.00", "$237.64"] { #expect(closed.contains(total), "Fuel, Lodging and Total have their figures: \(closed)") }
        let p = try await CostsSnapshot.frames(page(open: false), width: 356)
        let row = try #require(p.frame("overview.figures")), leg = try #require(p.frame("summary.byLeg"))
        #expect(row.minY >= leg.maxY && row.height >= IterSize.hitTargetPlatform && row.height < 1.5 * IterSize.hitTargetPlatform, "the last row, alone, a target high: \(row) \(leg)")
        let open = try await CostsSnapshot.frames(page(open: true), width: 356)
        #expect(try #require(open.frame("overview.figures.foot")).minY > row.minY && open.frame("overview.figures.foot")!.width > 300, "the foot under it")
    }
    #endif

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
        #expect(pane.showsTitle && !pane.stopsInRoute && !pane.omitsUnknownCosts)
    }

    /// On the Mac day page, the route line ends with the stop count, unknown costs leave the facts grid (leaving one row of four when no cost is known), and known costs form the second row with no dash.
    @Test func theDayPagePutsStopCountOnTheRouteLineAndOmitsUnknownCosts() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        defer { f.navigator.closeTrip() }
        let id = try #require(f.canyonCountry).id
        f.models.showsCosts(for: id)
        let costs = try #require(f.models.costsModel(for: id))
        #expect(await PanelFixture.wait(.seconds(60)) { costs.summary != nil })
        let page = DayPage(models: f.models, tripID: id)
        let d0 = try #require(page.dayHeader)
        let v0 = try #require(page.dayPane(d0, locale: us)).values(locale: us)
        #expect(v0.route == "Lodging in Page · 2 stops", "\(String(describing: v0.route))")
        #expect(v0.facts.map(\.label) == [CostsWords.leave, CostsWords.arrive, CostsWords.driving, CostsWords.distance], "\(v0.facts)")
        #expect(!v0.facts.contains { $0.value == CostsText.unknown }, "no dash for an unknown cost: \(v0.facts)")

        // Montana day 1 (Fuel, Lodging, Day total all known) and day 2 (Fuel and Day total known, Lodging unknown, 1 skipped).
        let m1 = try await TimelineLive.montanaSeeded(day: 0)
        let mp1 = DayPage(models: m1.models, tripID: m1.id)
        let mh1 = try #require(mp1.dayHeader)
        let mv1 = try #require(mp1.dayPane(mh1, locale: us)).values(locale: us)
        #expect(mv1.route == "Great Falls → Lodge at Whitefish Lake · 2 stops", "\(String(describing: mv1.route))")
        #expect(mv1.facts.map(\.label) == [CostsWords.leave, CostsWords.arriveAbout, CostsWords.driving, CostsWords.distance, CostsWords.fuel, CostsWords.lodging, CostsWords.dayTotal], "\(mv1.facts)")
        #expect(!mv1.facts.contains { $0.value == CostsText.unknown }, "\(mv1.facts)")

        let m2 = try await TimelineLive.montanaSeeded(day: 1)
        let mp2 = DayPage(models: m2.models, tripID: m2.id)
        let mh2 = try #require(mp2.dayHeader)
        let mv2 = try #require(mp2.dayPane(mh2, locale: us)).values(locale: us)
        #expect(mv2.route == "Lodge at Whitefish Lake → Spokane · 3 stops · 1 skipped", "\(String(describing: mv2.route))")
        #expect(mv2.facts.map(\.label) == [CostsWords.leave, CostsWords.arriveAbout, CostsWords.driving, CostsWords.distance, CostsWords.fuel, CostsWords.dayTotal], "\(mv2.facts)")
        #expect(!mv2.facts.contains { $0.value == CostsText.unknown }, "Lodging dash omitted on Montana day 2: \(mv2.facts)")

        // At 380 and 440 pt, Day 1's four facts sit on one row of four columns.
        for width in [CGFloat(380), 440] {
            let p = try await CostsSnapshot.frames(DayPage(models: f.models, tripID: id), width: width, height: 1500)
            let vals = try ["Leave", "Arrive", "Driving", "Distance"].map { try #require(p.frame("day.pair.\($0).value"), "\($0) at \(width)") }
            #expect(Set(vals.map { $0.minY.rounded() }).count == 1 && Set(vals.map { $0.minX.rounded() }).count == 4, "\(width) pt: \(vals)")
            #expect(p.frame("day.pair.Stops.value") == nil && p.frame("day.pair.Fuel.value") == nil, "no Stops or unknown cost pairs drawn")
        }
    }

    #if os(macOS)
    /// Day 1's drawn text has no dash for an unknown cost, "Estimated" does not appear on a drive, "Drives estimated" appears once, and "Drives estimated" and "Moon" share one line under the light bar.
    @Test func day1DrawnTextHasNoDashNoDriveEstimatedAndOneStatusLineWithMoon() async throws {
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        defer { f.navigator.closeTrip() }
        let id = try #require(f.canyonCountry).id
        f.models.showsCosts(for: id)
        let costs = try #require(f.models.costsModel(for: id))
        #expect(await PanelFixture.wait(.seconds(60)) { costs.summary != nil })
        f.models.buildModel(for: id).selectDay(0)
        let page = DayPage(models: f.models, tripID: id)
        let lines = try await drawnLines(page, height: 1_000)
        let isDash: (String) -> Bool = { line in ["–", "—", "-"].contains { line == $0 || line.hasSuffix(" \($0)") || line.hasSuffix("·\($0)") } }
        #expect(!lines.contains(where: isDash), "no dash drawn on day 1: \(lines)")
        let drivesEstimatedCount = lines.filter { $0.contains("Drives estimated") }.count
        #expect(drivesEstimatedCount == 1, "Drives estimated appears once: \(lines)")
        #expect(!lines.contains { $0.contains("Estimated") }, "Estimated does not appear on a drive: \(lines)")
        let p = try await CostsSnapshot.frames(page, width: 380, height: 1_000)
        let bar = try #require(p.frame("day.lightBar"))
        let note = try #require(p.frame("day.statusNote"), "status note under bar: \(p.frames.keys.sorted())")
        let moon = try #require(p.frame("day.moonCaption"), "moon under bar: \(p.frames.keys.sorted())")
        #expect(note.minY >= bar.maxY - 1 && moon.minY >= bar.maxY - 1, "both under light bar: bar \(bar), note \(note), moon \(moon)")
        #expect(abs(note.midY - moon.midY) < 2 && note.maxX < moon.minX, "Drives estimated and Moon share one line: note \(note), moon \(moon)")
    }
    #endif

    /// When a day mixes estimated and routed drives, only the estimated drives say "Estimated"; when every drive is estimated, none of them repeats it.
    @Test func aMixedDayDrawsEstimatedOnlyOnItsEstimatedDrives() async throws {
        let origin = Date(timeIntervalSinceReferenceDate: 0)
        let est1 = TimelineItem(id: "d0", kind: .drive(.init(leave: origin, park: origin.addingTimeInterval(1800), minutes: 30, distance: .tenths(250, .miles), basis: "Estimated", isEstimate: true, index: 0)))
        let est2 = TimelineItem(id: "d1", kind: .drive(.init(leave: origin, park: origin.addingTimeInterval(2400), minutes: 40, distance: .tenths(320, .miles), basis: "Estimated", isEstimate: true, index: 1)))
        let routed = TimelineItem(id: "d2", kind: .drive(.init(leave: origin, park: origin.addingTimeInterval(3000), minutes: 50, distance: .tenths(410, .miles), basis: "Typical traffic", isEstimate: false, index: 2)))
        let allEstimated = [est1, est2]
        let mixed = [est1, routed]
        if case .drive(let d0) = est1.kind, case .drive(let d1) = est2.kind, case .drive(let d2) = routed.kind {
            #expect(DayTimelineView.drawnBasis(for: d0, in: allEstimated, omitsUniformEstimated: true) == nil)
            #expect(DayTimelineView.drawnBasis(for: d1, in: allEstimated, omitsUniformEstimated: true) == nil)
            #expect(DayTimelineView.drawnBasis(for: d0, in: allEstimated, omitsUniformEstimated: false) == "Estimated")
            #expect(DayTimelineView.drawnBasis(for: d0, in: mixed, omitsUniformEstimated: true) == "Estimated")
            #expect(DayTimelineView.drawnBasis(for: d2, in: mixed, omitsUniformEstimated: true) == "Typical traffic")
        }
        #if os(macOS)
        let f = try PanelFixture()
        #expect(await f.settleTrip())
        let id = try #require(f.canyonCountry).id
        let mixedView = DayTimelineView(models: f.models, tripID: id, day: 0, items: mixed, openLeave: .constant(nil), omitsUniformEstimatedBasis: true)
        let mixedLines = try await drawnLines(mixedView, height: 300)
        #expect(mixedLines.filter { $0.contains("Estimated") }.count == 1 && mixedLines.contains { $0.contains("Typical traffic") }, "mixed day: \(mixedLines)")
        let uniformView = DayTimelineView(models: f.models, tripID: id, day: 0, items: allEstimated, openLeave: .constant(nil), omitsUniformEstimatedBasis: true)
        let uniformLines = try await drawnLines(uniformView, height: 300)
        #expect(!uniformLines.contains { $0.contains("Estimated") }, "all-estimated day: \(uniformLines)")
        #endif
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
        let drawn = try #require(try overview(f, id, addFuelPrice: {}).drawnTotals.first { $0.label == CostsWords.fuel })
        #expect(drawn.value == "No price" && drawn.caption == CostsWords.addPrice && drawn.captionIsAction, "drawn in words, with its Add Price: \(drawn)")
        let silent = try #require(try overview(f, id).totalsFacts.first { $0.label == CostsWords.fuel })
        #expect(silent.caption == nil && !silent.captionIsAction, "with nothing to answer it, a dash alone")
        #expect(try !overview(f, id).drawnTotals.contains { $0.label == CostsWords.fuel }, "which the overview leaves out")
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
        try await PanelSnapshot.assertMatches(TripOverviewPage(models: f.models, tripID: id, onSelectDay: { _ in }).panelInspectorSurface(),
                                              name: "m3-overview-380", size: CGSize(width: 380, height: 1500), variants: [.light, .dark])
    }

    @Test func m3DayPageAtTheColumnsWidth() async throws {
        let (f, id) = try await settledTrip()
        defer { f.navigator.closeTrip() }
        f.models.buildModel(for: id).selectDay(1)
        try await PanelSnapshot.assertMatches(DayPage(models: f.models, tripID: id).panelInspectorSurface(),
                                              name: "m3-day-380", size: CGSize(width: 380, height: 1500), variants: [.light, .dark, .clock24])
    }
    #endif
}
