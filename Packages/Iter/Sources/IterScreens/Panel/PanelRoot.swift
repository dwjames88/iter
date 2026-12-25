import SwiftUI
import IterFeatures
import IterModel
import IterUI

/// The panel's content (DESIGN 1): the screen for `AppNavigator`'s root and top level, with the bar or search row that screen has. It adds
/// no surface of its own (the shell's sheet, sidebar or inspector supplies it), takes the width and height it is given, and moves only by
/// asking the navigator. It holds no `NavigationStack`: the shell wraps it in one bound to `AppNavigator.path` when it wants the system's
/// push, and hides this view's search row and bars (`showsSearchRow`, `showsBars`) when the system draws its own.
///
/// `init(models:level:...)` draws one level of the stack and no other, whatever the navigator's top is: the shell's stack draws each of
/// its pages that way, so a page under a push keeps showing what it showed.
public struct PanelRoot: View {
    let models: PanelModels
    var presentation: PanelPresentation
    var showsSearchRow: Bool
    var showsBars: Bool
    /// The trip's root page is the root of its stack in the inspector (Mac, iPad): its bar shows Close where a pushed level has Back, and
    /// the window's toolbar keeps Share (frame 10). Everywhere else (the iPhone sheet) the trip is a pushed level and has Back.
    var closesTrip = false
    /// The level this view is for: nil follows the navigator's top; `.some(route)` is that level and `.some(nil)` the root page.
    var pinned: PanelRoute??

    @Environment(\.locale) private var locale
    @Environment(\.panelTripShare) private var tripShare

    public init(models: PanelModels, presentation: PanelPresentation = .platform, showsSearchRow: Bool = true, showsBars: Bool = true,
                closesTrip: Bool = false) {
        self.models = models
        self.presentation = presentation
        self.showsSearchRow = showsSearchRow
        self.showsBars = showsBars
        self.closesTrip = closesTrip
    }

    /// One level addressed by its route; nil is the root page (Home, or the Go tray when Go is the root).
    public init(models: PanelModels, level: PanelRoute?, presentation: PanelPresentation = .platform, showsSearchRow: Bool = true,
                showsBars: Bool = true, closesTrip: Bool = false) {
        self.init(models: models, presentation: presentation, showsSearchRow: showsSearchRow, showsBars: showsBars, closesTrip: closesTrip)
        pinned = .some(level)
    }

    /// The screen this view draws.
    var screen: PanelScreen { PanelScreen(root: navigator.root, top: pinned ?? navigator.top) }

    private var navigator: AppNavigator { models.navigator }
    private var find: FindModel { models.find }
    private var detent: PanelDetent { navigator.detent }
    /// The detent a bar title looks at: only the iPhone sheet has one (the sidebar and the inspector do not).
    private var titleDetent: PanelDetent? { presentation == .sheet ? detent : nil }

    public var body: some View {
        VStack(spacing: 0) {
            level
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.panelPresentation, presentation)
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: navigator.path)
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // MARK: Levels

    @ViewBuilder private var level: some View {
        switch screen {
        case .home: home
        case .goTray: GoTrayView(models: models, detent: detent)
        case .homeOverGo, .seeAll: bar { home }
        case .suggestions:
            searchRow(.cancel)
            SuggestionsView(models: models, detent: detent)
        case .results:
            searchRow(.more)
            ResultsView(models: models, detent: detent)
        case .place(let id):
            bar(title: models.barTitle(for: .place(id), detent: titleDetent), trailing: { placeShare }) {
                Self.placeCard(for: screen, models: models, detent: detent).onAppear { models.openPlace(id) }
            }
        case .stop(let trip, let stop):
            bar(title: models.barTitle(for: .stop(trip: trip, stop: stop), detent: titleDetent), trailing: { placeShare }) {
                Self.placeCard(for: screen, models: models, detent: detent).onAppear { models.openStop(trip: trip, stop: stop) }
            }
        case .garage:
            bar(title: models.levelTitle(for: .garage), trailing: { EmptyView() }) { GarageLevel(models: models) }
        case .tripVehicle(let id):
            bar(title: models.levelTitle(for: .tripVehicle(id)), trailing: { EmptyView() }) { TripVehicleLevel(models: models, tripID: id) }
        case .tripSummary(let id):
            bar(title: models.levelTitle(for: .tripSummary(id)), trailing: { EmptyView() }) { TripSummaryLevel(models: models, tripID: id) }
        case .addStop(let trip, let day):
            bar(title: models.levelTitle(for: .addStop(trip: trip, day: day)), trailing: { EmptyView() }) { AddStopPage(models: models, tripID: trip, day: day, presentation: .page) }
        case .trip(let id):
            // In the inspector the window's toolbar has Share (frame 10), so the bar keeps the trip's More menu alone.
            bar(title: models.barTitle(for: .trip(id), detent: titleDetent), trailing: { if !closesTrip, let tripShare { tripShareButton(trip: id, action: tripShare) }; tripMenu }) {
                TripView(models: models, tripID: id, detent: detent)
            }
        }
    }

    /// The card a level draws. A stop's carries its trip's and its own id (so what the stop adds to the card can be made from them); a place's
    /// carries none.
    static func placeCard(for screen: PanelScreen, models: PanelModels, detent: PanelDetent) -> PlaceCardView {
        if case .stop(let trip, let stop) = screen { return PlaceCardView(models: models, detent: detent, stop: PlaceCardStop(trip: trip, stop: stop)) }
        return PlaceCardView(models: models, detent: detent)
    }

    private var home: some View {
        VStack(spacing: 0) {
            searchRow(.more)
            HomeView(models: models, detent: detent)
        }
    }

    // MARK: Search row

    @ViewBuilder private func searchRow(_ trailing: PanelSearchRow.Trailing) -> some View {
        if showsSearchRow {
            PanelSearchRow(find: find, trailing: trailing,
                           onFocus: { navigator.beginSearch() },
                           onSubmit: { navigator.submitSearch(find) },
                           onClear: { navigator.clearSearchField(find) },
                           onCancel: { navigator.clearSearch(find) })
        }
    }

    // MARK: Bar

    /// The bar of a stacked level (the sheet, the sidebar, the inspector): Back at the leading edge, the level's own buttons at the trailing
    /// edge, and no Close on a card, which would do what Back does (R3, DESIGN 2.4 chrome). The trip is the inspector's root page: it has
    /// no stack to go back in, so its bar shows Close in Back's place (`PanelScreen.barLeading`), which closes the trip. The Mac's floating card is in no stack and draws
    /// its own Share and Close (`PlaceCardHost`), so it never uses this bar.
    private func bar<Content: View, Trailing: View>(title: String? = nil, @ViewBuilder trailing: () -> Trailing, @ViewBuilder content: () -> Content) -> some View {
        let leading = screen.barLeading(canGoBack: navigator.canGoBack, closesTrip: closesTrip)
        return VStack(spacing: 0) {
            if showsBars {
                PanelBar(showsBack: leading == .back, showsClose: leading == .close, title: title, onBack: { navigator.back(from: pinned ?? navigator.top) },
                         onClose: { navigator.closeTrip() }, trailing: trailing)
            }
            content()
        }
    }

    private func bar<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        bar(trailing: { EmptyView() }, content: content)
    }

    /// Share on a place's or a stop's bar: the system's share sheet for the open card's Apple Maps link (the More menu's Share is the same link).
    private var placeShare: some View {
        PanelCircleShare(url: models.find.card.map { PlaceCardView.mapsURL($0) }, subject: models.find.card?.name ?? "",
                         label: String(localized: "Share", locale: locale, comment: "VoiceOver: share the open place or trip"))
    }

    /// Share on the trip's bar, only where the host supplies what it does (`panelTripShare`).
    private func tripShareButton(trip: UUID, action: @escaping @MainActor (UUID) -> Void) -> some View {
        PanelCircleButton(systemImage: "square.and.arrow.up", label: String(localized: "Share", locale: locale, comment: "VoiceOver: share the open place or trip"),
                          action: { action(trip) })
            .iterProbe("bar.tripShare")
    }

    private var tripMenu: some View {
        PanelCircleMenu(systemImage: "ellipsis", label: String(localized: "More", locale: locale, comment: "VoiceOver: the trip's More menu")) {
            PanelTripMenuItems(onTripSettings: PanelTripMenuItems.opener(models: models, trip: screen.openTrip))
        }
    }
}

/// Which screen the panel shows: the root's own when nothing is pushed, else the top level's. A value so the choice can be read without
/// drawing (`PanelRoot` switches over it; the navigation tests assert it).
public enum PanelScreen: Equatable, Sendable {
    case home, goTray, homeOverGo, suggestions, results, seeAll
    case place(UUID)
    case stop(trip: UUID, stop: UUID)
    case trip(UUID)
    /// The road-trip levels (each needs the container's costs store): Settings' Garage alone, and the open trip's vehicle chooser and Summary.
    case garage
    case tripVehicle(UUID)
    case tripSummary(UUID)
    /// The trip's Add Stop page for a day (a level of the trip's stack; the regular layouts use a popover over the Add Stop row instead).
    case addStop(trip: UUID, day: Int)

    public init(root: IterFeatures.PanelRoot, top: PanelRoute?) {
        switch top {
        case nil: self = root == .go ? .goTray : .home
        case .home?: self = .homeOverGo
        case .suggestions?: self = .suggestions
        case .results?: self = .results
        case .place(let id)?: self = .place(id)
        case .stop(let trip, let stop)?: self = .stop(trip: trip, stop: stop)
        case .trip(let id)?: self = .trip(id)
        case .allTrips?, .savedPlaces?: self = .seeAll
        case .garage?: self = .garage
        case .tripVehicle(let id)?: self = .tripVehicle(id)
        case .tripSummary(let id)?: self = .tripSummary(id)
        case .addStop(let trip, let day)?: self = .addStop(trip: trip, day: day)
        }
    }
}

/// What stands at the leading edge of a level's bar (DESIGN 2.4 chrome, R3, L6): Back on every level that has a stack to go back in, and
/// Close only on the page that is the root of its stack, the trip in the inspector, which has none. Never both, and never a Close on a card.
public enum PanelBarLeading: Equatable, Sendable {
    case back, close, none
}

extension PanelScreen {
    public func barLeading(canGoBack: Bool, closesTrip: Bool = false) -> PanelBarLeading {
        switch self {
        case .trip: closesTrip ? .close : (canGoBack ? .back : .none)
        case .home, .goTray: .none
        case .homeOverGo, .suggestions, .results, .seeAll, .place, .stop: canGoBack ? .back : .none
        // The road-trip levels are pushed over the trip, whose own bar shows Close: they never do (Back returns to the trip or the stop under them).
        case .garage, .tripVehicle, .tripSummary, .addStop: canGoBack ? .back : .none
        }
    }
}

// MARK: The road-trip levels (each is drawn only with the container's costs store: without one the navigator never pushes it)

/// Settings' Garage as a level, for the render switch `-IterPanel garage`. Add and Edit open the vehicle sheet, by item (`PanelSheet.vehicle`).
struct GarageLevel: View {
    let models: PanelModels

    var body: some View {
        if let garage = models.garageModel() {
            GarageView(model: garage, onAdd: { models.navigator.openVehicleSheet(editing: nil) },
                       onEdit: { models.navigator.openVehicleSheet(editing: $0) })
        }
    }
}

/// The trip's vehicle chooser as a level of the trip's stack: `TripVehicleChooser` where the stack can push the Garage's pages, and the same rows with
/// the vehicle sheet for Add and Edit where it cannot (the Mac's inspector, `PanelModels.pushesGaragePages`). A tap on a row chooses it and comes back.
struct TripVehicleLevel: View {
    let models: PanelModels
    let tripID: UUID

    var body: some View {
        if let costs = models.costsModel(for: tripID), let garage = models.garageModel() {
            chooser(costs: costs, garage: garage)
                .onAppear { models.showsCosts(for: tripID) }
                .onDisappear { models.hidesCosts(for: tripID) }
        }
    }

    @ViewBuilder private func chooser(costs: TripCostsModel, garage: GarageModel) -> some View {
        if models.pushesGaragePages {
            TripVehicleChooser(costs: costs, garage: garage, makePicker: { models.makeVehiclePicker() }, makeForm: { models.makeVehicleForm($0) })
        } else {
            VehicleChooser(rows: garage.chooserRows, chosen: costs.inputs?.vehicle?.id,
                           onChoose: { costs.setVehicle($0); models.navigator.back(from: .tripVehicle(tripID)) },
                           onAddVehicle: { models.navigator.openVehicleSheet(editing: nil, chooseFor: tripID) },
                           onEditVehicle: { models.navigator.openVehicleSheet(editing: $0) })
        }
    }
}

/// The trip's Summary as a level of the trip's stack (DESIGN 2.12): the level gives the bar ("Summary", Back), the scroll view and the margin.
struct TripSummaryLevel: View {
    let models: PanelModels
    let tripID: UUID

    var body: some View {
        if let costs = models.costsModel(for: tripID) {
            let build = models.buildModel(for: tripID)
            ScrollView {
                if let summary = costs.summary {
                    TripSummaryView(summary, schedule: build.dayFacts, deviceZone: models.deviceZone, today: models.library.today,
                                    onChooseVehicle: { models.navigator.openVehicleChooser(trip: tripID) },
                                    onSetBasis: { costs.setBasis($0, customText: $1) },
                                    onCommitPrice: { costs.setYourPrice($0) },
                                    onUseAverages: { costs.clearYourPrice() },
                                    onUseLastPrice: { costs.useLastPrice() },
                                    onSelectDay: { models.selectSummaryDay(trip: tripID, day: $0) },
                                    onAddLodgingPrice: { models.navigator.addStayPrice(trip: tripID, stop: $0) })
                        .padding(.horizontal, PanelMetrics.margin)
                }
            }
            .onAppear { models.keepBuildOpenForSummary(trip: tripID); models.showsCosts(for: tripID) }
            .onChange(of: build.isOpen) { _, _ in models.keepBuildOpenForSummary(trip: tripID) }
            .onDisappear { models.hidesCosts(for: tripID) }
        }
    }
}
