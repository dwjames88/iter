import Foundation
import Observation
import IterFeatures
import IterGoActivity
import IterModel

/// What the panel's screens read, in one place the shells build once per window (DESIGN 1.1: the panel's owner is `AppNavigator`; the
/// models behind it are Find, Library, Build per trip, Conditions per place, and the Go snapshot). Every screen is bound read-only to
/// these in sample mode: a screen shows what the model holds and asks the navigator or the model to move; it keeps no state of its own
/// that a number depends on. Nothing here reads the wall clock: `now` is the container's clock, which is fixed with `-IterNow`.
///
/// The Build and Conditions models are made on first use and kept, so a screen that comes back (Back from a place card to its trip)
/// finds the model it left, with its drives and scores already in.
@MainActor @Observable
public final class PanelModels {
    public let container: AppContainer
    public let navigator: AppNavigator
    public let find: FindModel
    public let library: LibraryModel
    public let recents: RecentSearches
    /// The Go tray's snapshot: `GoSample.<case>` for `-IterGoSample`, else whatever the Go engine last published (phase 2).
    public var goSnapshot: GoSnapshot?
    /// There is no network. Set by the shell from its path monitor; the screens show the offline row and the stale marks.
    public var isOffline = false
    /// The device's own zone: a place whose clock reads differently at that instant says so beside its time (DESIGN 4.1).
    public let deviceZone: TimeZone

    /// The language the cost figures are written in: the shell's (the container's clock format).
    @ObservationIgnored public let locale: Locale
    /// The window's undo manager, held weakly: the window owns it. Every cost write this window's models make registers on it (R14-3: an edit is
    /// undone in the window that made it, never in the key window), so a window gives it here when it has one (`Shell2.adoptUndoManager`) and the
    /// models already made take it at once.
    @ObservationIgnored public weak var undoManager: UndoManager? {
        didSet {
            for model in costs.values { model.undoManager = undoManager }
            garage?.undoManager = undoManager
        }
    }
    /// The window's Garage model, made once over the container's one store with the window's undo manager. nil without a store.
    @ObservationIgnored var garage: GarageModel?

    @ObservationIgnored var builds: [UUID: BuildModel] = [:]
    /// The trip's cost model, one per open trip in this window, over the container's one store. Dropped when the trip closes.
    @ObservationIgnored var costs: [UUID: TripCostsModel] = [:]
    /// How many screens of the trip show cost figures right now; the model is open while there is one.
    @ObservationIgnored var costsScreens: [UUID: Int] = [:]
    /// Which cost model each build model was attached to, so `buildModel(for:)` (called at every redraw) attaches once.
    @ObservationIgnored var attached: [UUID: ObjectIdentifier] = [:]
    @ObservationIgnored var conditions: [UUID: ConditionsModel] = [:]

    public init(container: AppContainer, navigator: AppNavigator, find: FindModel? = nil, library: LibraryModel? = nil,
                recents: RecentSearches? = nil, deviceZone: TimeZone = .autoupdatingCurrent, goSnapshot: GoSnapshot? = nil,
                locale: Locale = .current) {
        self.container = container
        self.navigator = navigator
        self.locale = locale
        let recents = recents ?? container.makeRecentSearches()
        self.recents = recents
        self.find = find ?? container.makeFindModel(recents: recents)
        self.library = library ?? container.makeLibraryModel(timeZone: deviceZone)
        self.deviceZone = deviceZone
        self.goSnapshot = goSnapshot ?? Self.sampleGo(container.options)
        navigator.goIsHosted = { [weak self] in self?.goSnapshot != nil }
        navigator.tripDidClose = { [weak self] id in self?.tripClosed(id) }
        navigator.tripDidOpen = { [weak self] id in self?.tripOpened(id) }
        if let open = navigator.split.trip { tripOpened(open) }
        navigator.hasCostsStore = container.costsStore != nil
        #if os(macOS)
        navigator.garageLivesInSettings = true   // the Mac keeps the Garage in its Settings window (REVIEW-12 finding 9)
        #endif
    }

    /// The container's clock.
    public var now: Date { container.now() }
    public var isSample: Bool { container.dataMode == .sample }

    /// `-IterGoSample <case>`: `GoSample.<case>.snapshot(now: renderNow)`; nil without the switch or for a name that is not a case.
    public static func sampleGo(_ options: LaunchOptions) -> GoSnapshot? {
        guard let name = options.goSample, let sample = GoSample(rawValue: name) else { return nil }
        return sample.snapshot(now: sample.renderNow)
    }

    /// The Go tray's clock: the sample's own moment while a sample shows, else the container's.
    public var goNow: Date {
        if let name = container.options.goSample, let sample = GoSample(rawValue: name) { return sample.renderNow }
        return now
    }

    /// A trip's model, made on first use with its day selected (`openingDay`): a trip shown by `TripView` always has one, whichever shell opens it.
    public func buildModel(for tripID: UUID) -> BuildModel {
        let m: BuildModel
        if let existing = builds[tripID] {
            m = existing
        } else {
            m = container.makeBuildModel(tripID: tripID)
            m.selectDay(openingDay(of: m, now: now))
            builds[tripID] = m
        }
        attachCosts(to: m, trip: tripID)
        return m
    }

    // MARK: The trip's costs

    /// The trip's cost model, made once while the trip is open, with this window's undo manager over the container's one store; nil with no
    /// store (every live container, until its saved store arrives), which is no cost screen.
    public func costsModel(for tripID: UUID) -> TripCostsModel? {
        if let model = costs[tripID] { return model }
        guard let model = container.makeTripCostsModel(tripID: tripID, store: container.costsStore, regional: container.regionalPrices,
                                                       timeZone: deviceZone, locale: locale, undoManager: undoManager) else { return nil }
        costs[tripID] = model
        return model
    }

    /// The plan reads the store's day settings and skipped stops, and hands the cost model its basis, from the moment the model is made and before
    /// the trip's `open()`. Without a store nothing is attached and the plan is as it was before the costs.
    private func attachCosts(to build: BuildModel, trip tripID: UUID) {
        guard let store = container.costsStore, let model = costsModel(for: tripID) else { return }
        guard attached[tripID] != ObjectIdentifier(model) else { return }
        attached[tripID] = ObjectIdentifier(model)
        build.attachCosts(store: store, model: model)
    }

    /// A screen of this trip that shows cost figures came on: the model opens (watches the store, asks for the regional averages the trip needs)
    /// on the first, and closes when the last has gone (`hidesCosts`). nil with no store.
    @discardableResult
    public func showsCosts(for tripID: UUID) -> TripCostsModel? {
        guard let model = costsModel(for: tripID) else { return nil }
        costsScreens[tripID, default: 0] += 1
        model.open()
        return model
    }

    public func hidesCosts(for tripID: UUID) {
        guard let count = costsScreens[tripID], count > 0 else { return }
        if count == 1 {
            costsScreens[tripID] = nil
            costs[tripID]?.close()
        } else {
            costsScreens[tripID] = count - 1
        }
    }

    // MARK: The Garage and the vehicle pages

    /// Whether the trip's vehicle chooser pushes the Garage's pages on its own stack (`TripVehicleChooser`: the phone's sheet stack, the iPad's inspector).
    /// The Mac's inspector is not a stack (`TripInspector`: a stack there took the window down on macOS 27.3), so there Add and Edit are the vehicle sheet.
    @ObservationIgnored public var pushesGaragePages: Bool = {
        #if os(macOS)
        false
        #else
        true
        #endif
    }()

    /// The window's Garage model (the chooser's rows, the Garage level's list), one per window, over the container's one store. nil with no store.
    public func garageModel() -> GarageModel? {
        if let garage { return garage }
        garage = container.makeGarageModel(store: container.costsStore, undoManager: undoManager)
        return garage
    }

    /// The EPA picker's model for Add Vehicle, one per push, with the window's undo manager. nil with no store.
    public func makeVehiclePicker() -> VehiclePickerModel? { container.makeVehiclePickerModel(store: container.costsStore, undoManager: undoManager) }

    /// The form's model for the Garage vehicle `id`, one per push. nil with no store or when the vehicle is gone.
    public func makeVehicleForm(_ id: UUID) -> VehicleFormModel? { container.makeVehicleFormModel(store: container.costsStore, editing: id, undoManager: undoManager) }

    // MARK: Summary's moves

    /// A Day pane on Summary was tapped: that day is the trip's selected day and Summary pops back to the trip.
    public func selectSummaryDay(trip: UUID, day: Int) {
        buildModel(for: trip).selectDay(day)
        navigator.back(from: .tripSummary(trip))
    }

    /// The title of a road-trip level's bar: "Summary", "Vehicle" and "Garage" (the words are the Costs lane's), and the Add Stop page's "Add Stop" (DESIGN 2.5). nil for every other level.
    /// What a card's Share shares: the open card's Apple Maps link (a link: nothing of the place is stored), nil until the card is read. One answer for the panel's bar and for the
    /// phone's and the iPad's page toolbars.
    public var shareURL: URL? { find.card.map { PlaceCardView.mapsURL($0) } }
    public var shareSubject: String { find.card?.name ?? "" }

    public func levelTitle(for route: PanelRoute) -> String? {
        switch route {
        case .tripSummary: CostsWords.summary
        case .tripVehicle: CostsWords.vehicleRow
        case .garage: CostsWords.Garage.title
        case .addStop: String(localized: "Add Stop", locale: locale)
        default: nil
        }
    }

    /// Summary's Day panes and totals read the trip's drives, which only an open build model fetches, and the trip's own page closes the model as it leaves the
    /// screen (it does when Summary is pushed over it, before or after Summary appears). While Summary is a level on the trip's stack the model is kept open: the
    /// level calls this when it appears and whenever the model closes.
    public func keepBuildOpenForSummary(trip: UUID) {
        guard navigator.path.contains(.tripSummary(trip)) else { return }
        openBuild(trip)
    }

    /// The Go tray with no Go behind it (no snapshot: a Go that stopped publishing, a restored state, any route not closed at its door) goes back to Home: a person is never left
    /// on a page that has nothing to show and no way back. A tray with a snapshot stays.
    public func leaveGoIfNothingRuns() {
        guard navigator.root == .go, goSnapshot == nil else { return }
        navigator.endGo()
    }

    /// The trip became the open one: its build model opens, which starts the lookup of every drive's road, and stays open until the trip leaves the path (`tripClosed`). That is
    /// the trip's, not its page's: the page draws nothing at the small detent and is covered by every level pushed over it, and a trip launched at its vehicle level or with the
    /// sheet small used to fetch no road at all (every drive dashed and straight).
    func tripOpened(_ id: UUID) {
        openBuild(id)
    }

    /// Opens a trip's build model. A model that was closed heard nothing of the library while it was: a trip deleted and brought back by Undo (found by real taps, flow 7i: "Trip
    /// not found" over a trip that was there) or a copy undone and redone left a model that had last looked when the trip was gone. A model being opened again therefore catches up
    /// first, which is nothing when the library did not change; the first open of a trip is not touched, so it costs what it did.
    private func openBuild(_ id: UUID) {
        let reopening = builds[id] != nil
        let model = buildModel(for: id)
        if reopening, !model.isOpen { model.refreshIfChanged() }
        model.open()
    }

    /// The trip left the path: its cost model closes and is let go, which detaches it from the build model (that holds it weakly). Opening the
    /// trip again makes a new one.
    func tripClosed(_ id: UUID) {
        costsScreens[id] = nil
        attached[id] = nil
        costs.removeValue(forKey: id)?.close()
        builds[id]?.close()   // Summary may have been the only screen that kept it open
    }

    /// The day a trip opens on: the day that contains now while the trip is under way; otherwise the first day whose last window has not
    /// ended; otherwise the first day. nil for a trip with no days.
    func openingDay(of model: BuildModel, now: Date) -> Int? {
        let days = model.rows.compactMap { row -> BuildDayHeader? in if case .dayHeader(let h) = row.kind { h } else { nil } }
        if let today = days.first(where: { LocalDay(now, in: $0.timeZone) == $0.date }) { return today.index }
        var lastEnd: [Int: Date] = [:]
        for row in model.rows {
            if case .stop(let s) = row.kind, let end = s.windowEnd { lastEnd[row.day] = max(lastEnd[row.day] ?? end, end) }
        }
        return (days.first { (lastEnd[$0.index] ?? .distantPast) > now } ?? days.first)?.index
    }

    public func conditionsModel(for place: Place) -> ConditionsModel {
        if let m = conditions[place.id] { return m }
        let m = container.makeConditionsModel(place: place)
        conditions[place.id] = m
        return m
    }

    /// The card's modules show the window its chip names: that day and that kind of window, until the user chooses another cell of the week
    /// (a card opened from Results is scored on the results' shared window, which need not be the place's own).
    func follow(_ conditions: ConditionsModel) {
        guard let score = find.cardScore, conditions.selectedWindow == nil else { return }
        if let cell = conditions.week.lazy.flatMap(\.cells).first(where: { $0.day == score.day && $0.kind == score.kind }) { conditions.select(cell) }
        else { conditions.select(day: score.day) }
    }

    /// The place a `.place(id)` level shows: the Find card's place when it is that one, else the saved place of that id, selected
    /// into Find so the card, the score and the pin are the same ones.
    public func openPlace(_ id: UUID) {
        if find.card?.place.id == id { return }
        if let place = library.place(id: id) { find.selectPlace(place) }
    }

    /// The place a `.stop` level shows: the stop's place, selected into Find so the card, the score and the pin are the same ones (as
    /// `openPlace`). A stop whose place is gone from the library (or that is gone itself) has no card: the selection is cleared, so the
    /// stop's page says "No place selected" and never shows the card that was open before.
    public func openStop(trip: UUID, stop: UUID) {
        guard let placeID = buildModel(for: trip).stops.first(where: { $0.id == stop })?.placeID, library.place(id: placeID) != nil else {
            find.deselect()
            return
        }
        openPlace(placeID)
    }

    /// A tap on a stop's row (DESIGN 2.5): the stop's place becomes the card and the stop's card is pushed. The row's button runs this and
    /// nothing else, so a test can run what the tap runs.
    public func selectStop(trip: UUID, stop: UUID) {
        openStop(trip: trip, stop: stop)
        navigator.showStop(trip: trip, stop: stop)
    }

    /// The name a pushed level carries in the bar at the iPhone's small detent, where the sheet leaves no room for the level's own large name
    /// (DESIGN 2.4 chrome and 2.5): the place's name on a card or a stop, the trip's on a trip. Nil at every larger detent (the name is on
    /// screen), where there is no detent (`detent` is nil on the Mac and in a sidebar: a Mac bar is not retitled after a Go session left
    /// the navigator's detent at small) and on levels whose bar has no title. The system bar and the Panel's own bar both read it.
    public func barTitle(for route: PanelRoute, detent: PanelDetent?) -> String? {
        guard detent == .small else { return nil }
        switch route {
        case .place, .stop: return find.card?.name
        case .trip(let id): return library.trips.first { $0.id == id }?.name
        default: return nil
        }
    }
}
