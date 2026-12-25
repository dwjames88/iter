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

    @Environment(\.locale) private var locale

    public init(models: PanelModels, tripID: UUID, wantsPrice: Bool = false, priceShown: @escaping () -> Void = {}, onSelectDay: @escaping (Int) -> Void) {
        self.models = models
        self.tripID = tripID
        self.wantsPrice = wantsPrice
        self.priceShown = priceShown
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
                    if let header = model.header { content(header) } else { notFound }
                }
                .padding(.horizontal, PanelMetrics.margin)
                .padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
            .onAppear { showPriceIfAsked(proxy) }
            .onChange(of: wantsPrice) { showPriceIfAsked(proxy) }
            .onChange(of: costs?.summary != nil) { showPriceIfAsked(proxy) }   // the figures arrive after the page: the box is there to scroll to only then
        }
        .onAppear { models.showsCosts(for: tripID) }
        .onDisappear { models.hidesCosts(for: tripID) }
    }

    private func showPriceIfAsked(_ proxy: ScrollViewProxy) {
        guard wantsPrice, costs?.summary != nil else { return }
        proxy.scrollTo(TripSummaryView.priceAnchor, anchor: .top)
        priceShown()
    }

    @ViewBuilder private func content(_ header: BuildHeader) -> some View {
        Text(header.name).font(Self.titleFont).foregroundStyle(IterText.primary).fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader).iterProbe("overview.name")
        if let costs, let summary = costs.summary {
            TripSummaryView(summary, schedule: model.dayFacts, deviceZone: models.deviceZone, today: today,
                            onChooseVehicle: { models.navigator.openVehicleChooser(trip: tripID) },
                            onSetBasis: { costs.setBasis($0, customText: $1) }, onCommitPrice: { costs.setYourPrice($0) },
                            onUseAverages: { costs.clearYourPrice() }, onUseLastPrice: { costs.useLastPrice() },
                            onSelectDay: onSelectDay, onAddLodgingPrice: { models.navigator.addStayPrice(trip: tripID, stop: $0) },
                            style: .overview)
        } else {
            scheduleOnlyDays(header)
        }
    }

    /// With no costs store: each day as a row with its schedule's figures (route, Leave, Arrive, Driving, Distance, Stops), none of the money.
    @ViewBuilder private func scheduleOnlyDays(_ header: BuildHeader) -> some View {
        VStack(alignment: .leading, spacing: IterSpace.sm) {
            Text(CostsWords.daysSection).font(IterFont.footnoteSemibold).foregroundStyle(IterText.secondary).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(model.dayItems) { item in
                    if let pane = TripView.dayPane(day: item.index, build: model, costs: nil, deviceZone: models.deviceZone, today: today, locale: locale) {
                        OverviewDayRow(values: pane.values(locale: locale), select: { onSelectDay(item.index) })
                        Divider()
                    }
                }
            }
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

/// One day on the overview: its title, route and three figures, one button that opens the day (DESIGN 2.12: the Day panes of Summary, made rows). The figures are the Day pane's own
/// (Distance, Driving, and the day's total where the trip has a cost model).
struct OverviewDayRow: View {
    let values: DayPaneValues
    let select: () -> Void

    /// "233.1 mi · 5 h 14 min · $211.62": the pane's Distance, Driving and Day total, in that order, whichever of them it has.
    var figures: String {
        [CostsWords.distance, CostsWords.driving, CostsWords.dayTotal].compactMap { label in values.facts.first { $0.label == label }?.value }.joined(separator: " · ")
    }

    var body: some View {
        Button(action: select) {
            HStack(alignment: .firstTextBaseline, spacing: IterSpace.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(values.title).font(IterFont.headline).foregroundStyle(IterText.primary)
                    if let route = values.route { Text(route).font(IterFont.subheadline).foregroundStyle(IterText.secondary).fixedSize(horizontal: false, vertical: true) }
                    Text(figures).font(IterFont.subheadline.monospacedDigit()).foregroundStyle(IterText.secondary)
                }
                Spacer(minLength: IterSpace.sm)
                Image(systemName: "chevron.right").font(IterFont.footnoteSemibold).foregroundStyle(IterText.tertiary).accessibilityHidden(true)
            }
            .padding(.vertical, IterSpace.sm)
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
