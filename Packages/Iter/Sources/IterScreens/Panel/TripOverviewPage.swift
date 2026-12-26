import SwiftUI
import IterCosts
import IterFeatures
import IterModel
import IterUI

/// The open trip's overview, the root page of the Mac's content column (DESIGN 1.4, 2.12; REVIEW-12 section C): the trip's name, how it is going (forecasts, offline pack), then the trip's
/// money and its days in one place: the totals, the days (one tap opens that day, as choosing it in the sidebar does), the vehicle and Your price, the lodging, By Leg. It is the trip's old
/// Costs bar and Summary made one page, so Your price is typed here and nowhere else on the Mac (Trip Settings mirrors it). Without a costs store (a live library) it keeps the name, the status and
/// the days with their schedule: no money is drawn and nothing that needs the store is reachable.
public struct TripOverviewPage: View {
    let models: PanelModels
    let tripID: UUID
    /// A day chosen on the overview opens that day's page. The window decides what that is (on the Mac, the same choice as the sidebar's day row); the page only asks.
    let onSelectDay: (Int) -> Void
    /// An Add Price on a day's page asks for the Fuel box (REVIEW-12: "a drive row's Add Price jumps there"): the page scrolls to it and says it has (`priceShown`), so the request is taken once.
    let wantsPrice: Bool
    let priceShown: () -> Void
    /// Whatever asked for the old vehicle-chooser page on the Mac (a stop's road section) gets the Vehicle row's pop-up here instead: the page shows it and says it has (`vehicleShown`).
    let wantsVehicle: Bool
    let vehicleShown: () -> Void

    @Environment(\.locale) private var locale
    /// The Vehicle row's pop-up (REVIEW-12 question 3, decided): the Garage's vehicles, and Manage Vehicles….
    @State private var choosingVehicle = false

    public init(models: PanelModels, tripID: UUID, wantsPrice: Bool = false, priceShown: @escaping () -> Void = {}, wantsVehicle: Bool = false,
                vehicleShown: @escaping () -> Void = {}, onSelectDay: @escaping (Int) -> Void) {
        self.models = models
        self.tripID = tripID
        self.wantsPrice = wantsPrice
        self.priceShown = priceShown
        self.wantsVehicle = wantsVehicle
        self.vehicleShown = vehicleShown
        self.onSelectDay = onSelectDay
    }

    /// The trip's name as the page's title: SF Title 1, bold, 22 pt on the Mac (REVIEW-12 question 1, decided: names are not New York on the Mac; `IterFont.name` is, and stays for the phone).
    static let titleFont = Font.system(.title, weight: .bold)

    private var model: BuildModel { models.buildModel(for: tripID) }
    private var costs: TripCostsModel? { models.costsModel(for: tripID) }
    private var today: LocalDay { models.library.today }

    public var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: IterSpace.lg) {
                    PanelStateNotes(models: models, showsSample: false)
                    if let header = model.header { content(header, proxy) } else { notFound }
                }
                .padding(.horizontal, PanelMetrics.margin)
                .padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
            .onAppear { answerRequests(proxy) }
            .onChange(of: wantsPrice) { answerRequests(proxy) }
            .onChange(of: wantsVehicle) { answerRequests(proxy) }
            .onChange(of: costs?.summary != nil) { answerRequests(proxy) }   // the figures arrive after the page: the box is there to scroll to only then
        }
        .onAppear { models.showsCosts(for: tripID) }
        .onDisappear { models.hidesCosts(for: tripID) }
    }

    /// What a day's Add Price or a stop's Choose Vehicle asked of this page: the Vehicle and Price card at the top of the column, or its pop-up, once the figures are there.
    private func answerRequests(_ proxy: ScrollViewProxy) {
        guard costs?.summary != nil else { return }
        if wantsPrice {
            showPrice(proxy)
            priceShown()
        }
        if wantsVehicle {
            showPrice(proxy)
            choosingVehicle = true
            vehicleShown()
        }
    }

    private func showPrice(_ proxy: ScrollViewProxy) { proxy.scrollTo(TripSummaryView.priceAnchor, anchor: .top) }

    /// Fuel has no figure because a price is missing: the trip's Fuel total is a dash and some drive offers Add Price. (A leg whose regional price is still being found offers none, and a trip with
    /// no vehicle has no fuel line to price.)
    static func fuelNeedsPrice(_ costs: TripCostsModel) -> Bool {
        costs.summary?.totals.fuel == CostsText.unknown && costs.driveFuel.contains { $0.showsAddPrice }
    }

    /// The Totals box's Add Price under Fuel's "No price": the same move as a day's Add Price, to the Vehicle and Price card; nil where Fuel is unknown for another reason.
    private func addFuelPrice(_ costs: TripCostsModel, _ proxy: ScrollViewProxy) -> (() -> Void)? {
        guard Self.fuelNeedsPrice(costs) else { return nil }
        return { showPrice(proxy) }
    }

    @ViewBuilder private func content(_ header: BuildHeader, _ proxy: ScrollViewProxy) -> some View {
        Text(header.name).font(Self.titleFont).foregroundStyle(IterText.primary).fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader).iterProbe("overview.name")
        if model.stops.isEmpty { NoStopsYet(models: models, tripID: tripID, day: model.selectedDay ?? 0) }
        if let costs, let summary = costs.summary {
            TripSummaryView(summary, schedule: model.dayFacts, deviceZone: models.deviceZone, today: today,
                            onChooseVehicle: { choosingVehicle = true },
                            onSetBasis: { costs.setBasis($0, customText: $1) }, onCommitPrice: { costs.setYourPrice($0) },
                            onUseAverages: { costs.clearYourPrice() }, onUseLastPrice: { costs.useLastPrice() },
                            onSelectDay: onSelectDay, onAddLodgingPrice: { models.navigator.addStayPrice(trip: tripID, stop: $0) },
                            style: .overview, onAddFuelPrice: addFuelPrice(costs, proxy), choosingVehicle: $choosingVehicle,
                            vehiclePopover: AnyView(TripVehiclePopover(models: models, tripID: tripID, costs: costs)))
        } else {
            scheduleOnlyDays(header)
        }
    }

    /// With no costs store: each day as a row with its schedule's figures (route, Leave, Arrive, Driving, Distance, Stops), none of the money.
    @ViewBuilder private func scheduleOnlyDays(_ header: BuildHeader) -> some View {
        VStack(alignment: .leading, spacing: IterSpace.sm) {
            Text(CostsWords.daysSection).font(IterFont.footnoteSemibold).foregroundStyle(IterText.secondary).accessibilityAddTraits(.isHeader)
            OverviewDays(rows: model.dayItems.compactMap { item in
                TripView.dayPane(day: item.index, build: model, costs: nil, deviceZone: models.deviceZone, today: today, locale: locale)
                    .map { pane in OverviewDayRow(values: pane.values(locale: locale), select: { onSelectDay(item.index) }) }
            })
        }
    }

    private var notFound: some View {
        ContentUnavailableView {
            Label(String(localized: "Trip not found", locale: locale), systemImage: "point.bottomleft.forward.to.point.topright.scurvepath")
        } description: {
            Text("This trip is no longer in your library.")
        }
    }
}

/// The overview's days in one box, as its other sections are: the rows with a divider between them on the box's own content edges. A row reaches the box's sides, so all of its width opens the day.
struct OverviewDays: View {
    let rows: [OverviewDayRow]

    var body: some View {
        IterUI.ModuleCard {
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.values.dayIndex) { i, row in
                    if i > 0 { Divider().padding(.horizontal, IterModuleMetrics.padding) }
                    row
                }
            }
            .padding(.horizontal, -IterModuleMetrics.padding)
        }
        .iterProbe("overview.days")
    }
}

/// One day on the overview: its title, route and three figures, one button that opens the day (DESIGN 2.12: the Day panes of Summary, made rows). The figures are the Day pane's own
/// (Distance, Driving, and the day's total where the trip has a cost model).
struct OverviewDayRow: View {
    let values: DayPaneValues
    let select: () -> Void

    /// "233.1 mi · 5 h 14 min · $211.62": the pane's Distance, Driving and Day total, in that order, whichever of them it has.
    var figures: String {
        [CostsWords.distance, CostsWords.driving, CostsWords.dayTotal].compactMap { label in values.facts.first { $0.label == label }?.value }.joined(separator: " · ")
    }

    /// The figures as the row draws them: a day's total that is not known is left out, so no line ends in a dash. Distance and driving keep theirs (a drive still being worked out).
    var drawnFigures: String {
        [CostsWords.distance, CostsWords.driving, CostsWords.dayTotal].compactMap { label in
            values.facts.first { $0.label == label && !(label == CostsWords.dayTotal && $0.value == CostsText.unknown) }?.value
        }.joined(separator: " · ")
    }

    var body: some View {
        Button(action: select) {
            HStack(alignment: .firstTextBaseline, spacing: IterSpace.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(values.title).font(IterFont.headline).foregroundStyle(IterText.primary)
                    if let route = values.route { Text(route).font(IterFont.subheadline).foregroundStyle(IterText.secondary).fixedSize(horizontal: false, vertical: true) }
                    Text(drawnFigures).font(IterFont.subheadline.monospacedDigit()).foregroundStyle(IterText.secondary)
                }
                Spacer(minLength: IterSpace.sm)
                Image(systemName: "chevron.right").font(IterFont.footnoteSemibold).foregroundStyle(IterText.tertiary).accessibilityHidden(true)
            }
            .padding(.vertical, IterSpace.xs)
            .padding(.horizontal, IterModuleMetrics.padding)
            .frame(maxWidth: .infinity, minHeight: IterSize.hitTargetPlatform, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(values.spoken)
        .accessibilityValue(values.spokenFigures)
        .accessibilityHint(values.hint)
        .accessibilityAddTraits(.isButton)
        .iterProbe("overview.day.\(values.dayIndex)")
    }
}

/// The Vehicle row's pop-up on the overview (REVIEW-12 question 3, decided): the Garage's vehicles as the chooser's own rows with the trip's marked; choosing one sets it for the trip, one undo step
/// ("Change Vehicle", as the old page did), and closes the pop-up; under a divider, Manage Vehicles…, which opens Settings on its Garage tab. Add and Edit are the Garage's, in Settings.
struct TripVehiclePopover: View {
    let models: PanelModels
    let tripID: UUID
    let costs: TripCostsModel

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    static let width: CGFloat = 340

    /// The trip's vehicle, written at once: one undo step on the window's manager the cost model holds (`TripVehicleChooser.choose`).
    static func choose(_ id: UUID, on costs: TripCostsModel) { costs.setVehicle(id) }

    var body: some View {
        let rows = models.garageModel()?.chooserRows ?? []
        VStack(spacing: 0) {
            VehicleChooser(rows: rows, chosen: costs.inputs?.vehicle?.id, onChoose: { Self.choose($0, on: costs) })
                .frame(height: min(CGFloat(max(rows.count, 1)), 5) * 64 + 40)
            Divider()
            Button(String(localized: "Manage Vehicles…", locale: locale, comment: "The Mac vehicle pop-up's last item: opens Settings on the Garage tab")) {
                dismiss()
                models.navigator.openGarage()
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, minHeight: IterSize.hitTargetPlatform, alignment: .leading)
            .padding(.horizontal, IterSpace.md)
            .iterProbe("vehicle.manage")
        }
        .frame(width: Self.width)
    }
}
