import Foundation
import Observation
import IterModel

/// A sheet or panel any screen can ask the shell to show.
public enum AppSheet: Hashable, Identifiable, Sendable {
    /// New Trip, optionally from a template id (`TripTemplates`), optionally adding a place as its first stop.
    case newTrip(templateID: String?, firstPlace: UUID?)
    /// Change Dates for a trip.
    case changeDates(tripID: UUID)
    /// The place editor (⌘E) for a saved or own place.
    case editPlace(UUID)
    /// The file importer for `.iter` files.
    case importTrips
    public var id: Self { self }
}

/// A sheet the new shell presents over the panel for the road-trip views. A separate request from `AppSheet`, whose exhaustive switches belong to the
/// old shells: the old shells never read it. Each needs the container's costs store and is refused without one.
public enum PanelSheet: Hashable, Identifiable, Sendable {
    /// The vehicle sheet (DESIGN 2.14): the form of the vehicle with this id, or the EPA picker when nil. `chooseFor`: the trip a vehicle just
    /// added from its chooser becomes the vehicle of, once the sheet closes with it (the Mac's chooser, whose Garage pages are this sheet).
    case vehicle(editing: UUID?, chooseFor: UUID?)
    /// Trip Settings (DESIGN 2.13) for the trip with this id.
    case tripSettings(tripID: UUID)
    /// The place editor (DESIGN 2.8, Edit Place) for the library place with this id: the place card's More ▸ Edit Place. Needs no costs store.
    case placeEditor(place: UUID)
    public var id: Self { self }
}

/// Cross-screen navigation and requests, shared by the Mac shell and the iOS shells. Screens read it from the environment
/// and ask; the shell owns presentation (sheets, focus, windows). Not persisted itself: the shell restores `route`.
@MainActor @Observable
public final class AppNavigator {
    /// What the detail area shows (the sidebar selection on the Mac).
    public var route: AppRoute?
    /// A sheet the shell should present.
    public var sheet: AppSheet?
    /// A road-trip sheet the new shell should present (`PanelSheet`). Set only through `openVehicleSheet` and `openTripSettings`, which refuse without a costs store.
    public var panelSheet: PanelSheet?
    /// The trip whose Delete the person asked for from the More menu: the panel shows the confirmation while this is set, and clears it when it is answered. A request, not a sheet,
    /// because the menu is drawn in three hosts (the panel's bar, the phone's page toolbar and the iPad's inspector toolbar) and the confirmation belongs to the panel they all show.
    public var tripDeleteRequest: UUID?
    /// The Garage is a tab of the Settings window, not a level of the panel (the Mac: DESIGN 2.14, REVIEW-12 finding 9). Set by the Mac's models; the iPhone and the iPad keep
    /// the Garage level (`PanelRoute.garage`).
    @ObservationIgnored public var garageLivesInSettings = false
    /// Bumped to ask the app to open the Settings window on its Garage tab: what opens the Garage on the Mac (`openGarage`, and `-IterPanel garage`).
    public private(set) var settingsGarageRequest = 0
    /// The container has a costs store (set by `PanelModels` from `AppContainer.costsStore`). Every road-trip level and sheet is refused while it is false,
    /// so none is reachable in a live container.
    @ObservationIgnored public var hasCostsStore = false
    /// Bumped to ask the Find screen to focus its search field (⌘F).
    public private(set) var searchFocusRequest = 0
    /// Bumped to ask Find to run Search Here (⇧⌘F).
    public private(set) var searchHereRequest = 0
    /// Bumped to ask Find to enter Add Spot (drop a pin) mode (⇧⌘N).
    public private(set) var addSpotRequest = 0
    /// Bumped to ask the trip's Costs bar to come into view and take focus in Your price: a drive's Add Price (tc4b/API.md). The host scrolls to the
    /// bar, then focuses the field on the next turn of the main actor; `addPriceTrip` is the trip it is for.
    public private(set) var addPriceRequest = 0
    public private(set) var addPriceTrip: UUID?

    // MARK: The new panel (E13). The old shell never reads these.

    /// What sits at the bottom of the panel: Home, or the Go tray while a trip runs.
    public var root: PanelRoot = .home
    /// Whether a Go is hosted for this window: something that runs a trip and draws the tray (a Go snapshot). The window's models set it; a navigator on its own, as the tests
    /// make one, says yes. While it says no, nothing makes Go the root: the tray of a trip that cannot run has no way back (Start Trip once left people on it, 26 Dec).
    public var goIsHosted: () -> Bool = { true }
    /// The levels pushed over `root`, bottom first. Empty is the root itself. The sheet's `NavigationStack(path:)` and the
    /// Mac and iPad sidebar bind to it; Back removes exactly one level and swiping the sheet never touches it.
    public var path: [PanelRoute] = [] {
        didSet { announceTripChange(oldValue) }
    }
    /// Told, on the main actor, with the id of the open trip each time it leaves the path (closed, replaced by another trip, or popped by Back).
    /// The window's models let go of what they held for it.
    @ObservationIgnored public var tripDidClose: (@MainActor (UUID) -> Void)?
    /// Told, on the main actor, with the id of a trip each time it becomes the open trip, whatever level or detent then shows (G-A item 0: the trip's roads are fetched
    /// for as long as the trip is open, not for as long as its page is drawn). The window's models open the trip's build model on it.
    @ObservationIgnored public var tripDidOpen: (@MainActor (UUID) -> Void)?
    private func announceTripChange(_ old: [PanelRoute]) {
        let was = PanelPathSplit(old).trip, now = PanelPathSplit(path).trip
        guard was != now else { return }
        if let was { tripDidClose?(was) }
        if let now { tripDidOpen?(now) }
    }
    /// The iPhone sheet's height. Launch is medium; the methods below move it by the rules of DESIGN.md 1.2, and the user's own
    /// drag writes it directly and is never overridden afterwards (nothing here sets it except on those events).
    public var detent: PanelDetent = .medium
    /// The sidebar is hidden and a place card cannot float over the map: the split puts the cards in the inspector's stack, never in the
    /// hidden sidebar's (DESIGN.md 1.3, 1.4). The wide shells set it from their layout; it only matters while a trip is open.
    public var cardsInInspector = false
    /// A place card floats over the map (the Mac, while the free map is wide enough for it, DESIGN.md 1.4): it is one slot. A second place
    /// from the sidebar replaces the card, and a list pushed over it closes it, instead of the first card going down into the sidebar's
    /// stack. Set by the Mac shell from its layout; everywhere else cards are levels of a stack and nothing changes.
    public private(set) var cardsFloat = false

    /// The Mac shell's layout says whether cards float. When they start to (the window widened past the docking width), the sidebar's
    /// trailing run of place levels, which stacked while they were docked, collapses to the last one: a floating card is one slot, and
    /// the page under it would otherwise be a second copy of it.
    public func setCardsFloat(_ on: Bool) {
        guard on != cardsFloat else { return }
        cardsFloat = on
        guard on else { return }
        var split = self.split
        var sidebar = split.sidebar
        while sidebar.count >= 2, case .place = sidebar[sidebar.count - 1], case .place = sidebar[sidebar.count - 2] { sidebar.remove(at: sidebar.count - 2) }
        if sidebar != split.sidebar { split.sidebar = sidebar; path = split.path }
    }
    /// The trip's inspector is hidden by its toggle (the Mac's toolbar, the iPad's bar), though the trip stays open on the path, the map and
    /// the title (hide is not close). Opening a trip shows the inspector again.
    public var inspectorHidden = false

    public init(route: AppRoute? = .find) { self.route = route }

    public func open(_ route: AppRoute) { self.route = route }
    public func present(_ sheet: AppSheet) { self.sheet = sheet }
    public func focusSearch() { route = .find; searchFocusRequest += 1 }
    public func searchHere() { route = .find; searchHereRequest += 1 }
    public func addSpot() { route = .find; addSpotRequest += 1 }
    public func addPrice(trip: UUID) { addPriceTrip = trip; addPriceRequest += 1 }
    /// Bumped to ask the stop's Stay module to take focus in its Total: Summary's Add Price on an unpriced stay (the placement of the module is the card's).
    public private(set) var stayPriceRequest = 0
    public private(set) var stayPriceStop: UUID?

    // MARK: Panel moves (DESIGN.md 1.2, "How you move" and "Which detent when")

    /// The level on screen: the top of the stack, nil at the root.
    public var top: PanelRoute? { path.last }
    /// The top of the sidebar's stack, which is where a search and its cards live: the same as `top` unless a trip is open and the
    /// inspector has levels over the sidebar's (R11).
    private var sidebarTop: PanelRoute? { split.sidebar.last }
    /// The search field is focused and the Suggestions list is up.
    public var isSearching: Bool { sidebarTop == .suggestions }
    /// Back has somewhere to go.
    public var canGoBack: Bool { !path.isEmpty }

    /// Focusing the search field: Suggestions over what is showing, and the sheet goes large. Repeat calls change nothing more.
    public func beginSearch() {
        closeFloatingCard()
        if sidebarTop != .suggestions { path.append(.suggestions) }
        if detent != .large { detent = .large }
    }

    /// Return, or tapping the Ask row: Results replaces Suggestions (or lands on top of Home) and the sheet goes medium.
    public func showResults() {
        closeFloatingCard()
        if sidebarTop == .suggestions, let index = path.lastIndex(of: .suggestions) { path.remove(at: index) }
        if sidebarTop != .results { path.append(.results) }
        if detent != .medium { detent = .medium }
    }

    /// Back to Home with the typing and results gone, whatever was pushed on top of them. Over the Go tray this is the Home level;
    /// otherwise the empty stack. The detent stays where it is.
    public func clearSearch() {
        var split = self.split
        split.sidebar = Array(split.sidebar.prefix { $0 != .suggestions && $0 != .results })
        path = split.path
    }

    // MARK: The search field's actions: one rule for the Panel's own row, the iPhone sheet's field and the Mac sidebar's

    /// Return in the field: the model searches and Results replace Suggestions.
    public func submitSearch(_ find: FindModel) {
        find.submit()
        showResults()
    }

    /// Cancel, or the field left empty-handed: the search ends. The model forgets the text, the results and the selection, and the panel
    /// goes back as `clearSearch()` does.
    public func clearSearch(_ find: FindModel) {
        find.clear()
        clearSearch()
    }

    /// The field's clear button, Esc, or the text emptied: with Results in the sidebar (a card over them included) that ends the search;
    /// anywhere else (Suggestions) only the text goes and the list stays up for the next try.
    public func clearSearchField(_ find: FindModel) {
        if split.sidebar.contains(.results) { clearSearch(find) } else if !find.text.isEmpty { find.text = "" }
    }

    /// A place card from a row (medium) or from a pin (the detent does not change: small stays small and shows the name).
    /// A Suggestions level is transient and is replaced; Results stays underneath, so Back returns to it. A card that floats is one slot:
    /// another place replaces it (`cardsFloat`).
    public func showPlace(_ id: UUID, fromPin: Bool = false) {
        if sidebarTop == .suggestions, let index = path.lastIndex(of: .suggestions) { path.remove(at: index) }
        var split = self.split
        if split.sidebar.last != .place(id), split.inspector.last != .place(id) {
            if floatingCard != nil {
                var sidebar = split.sidebar
                sidebar[sidebar.count - 1] = .place(id)
                split.sidebar = sidebar
                path = split.path
            } else {
                path.append(.place(id))
            }
        }
        if !fromPin { detent = .medium }
    }

    /// The card that floats over the map, if one does: the sidebar's last level, a place, while cards float and are not in the inspector.
    private var floatingCard: UUID? {
        guard cardsFloat, !cardsInInspector, case .place(let id)? = split.sidebar.last else { return nil }
        return id
    }

    /// A list pushed over the sidebar closes the card that floats: a card is never a stack level beneath a list while cards float.
    private func closeFloatingCard() {
        guard floatingCard != nil else { return }
        var split = self.split
        split.sidebar = Array(split.sidebar.dropLast())
        path = split.path
    }

    /// Opens a trip (medium). One trip is open at a time, on every platform: another open trip is closed first (its stops and the
    /// inspector's levels go with it, the sidebar's stay), and the same trip is brought back to its root page. A Suggestions level under it
    /// goes, as it does under a card. The inspector shows again if it was hidden.
    public func showTrip(_ id: UUID) {
        bringTrip(id)
        inspectorHidden = false
        detent = .medium
    }

    /// The path rule behind `showTrip` and `showStop`: the trip is the one open trip, at its root page, over whatever the sidebar holds.
    private func bringTrip(_ id: UUID) {
        if sidebarTop == .suggestions, let index = path.lastIndex(of: .suggestions) { path.remove(at: index) }
        var split = self.split
        if let open = split.trip {
            split.inspector = []
            if open != id { split.closeTrip() }
            path = split.path
        }
        if self.split.trip != id { path.append(.trip(id)) }
    }

    /// Closes the open trip: it and its stops leave the path, and the sidebar's levels stay. The Mac's and the iPad's trip page does this
    /// with its Close; the iPhone's trip is a level in the sheet and goes with Back.
    public func closeTrip() {
        var split = self.split
        split.closeTrip()
        if split.path != path { path = split.path }
        inspectorHidden = false
    }

    // MARK: The road-trip levels and sheets (each refused without a costs store)

    /// Opens the Garage where it lives: the Settings window's Garage tab on the Mac, the Garage level of the panel on the iPhone and the iPad. Refused without a costs store.
    public func openGarage() {
        guard hasCostsStore else { return }
        if garageLivesInSettings { settingsGarageRequest += 1 } else if path.last != .garage { path.append(.garage) }
    }

    /// The trip's vehicle chooser over whatever the trip's stack shows (Back returns to it). The Costs bar's Choose Vehicle, a stop's road section's and
    /// Summary's Vehicle row ask for it. The trip is made the open one first when it is not. Asked again, it pops back to the one already open.
    public func openVehicleChooser(trip: UUID) { openTripLevel(.tripVehicle(trip), trip: trip) }

    /// The trip's Summary, as the chooser: the trip header's Days pair and the Costs bar's Summary row ask for it.
    public func openSummary(trip: UUID) { openTripLevel(.tripSummary(trip), trip: trip) }

    private func openTripLevel(_ level: PanelRoute, trip: UUID) {
        guard hasCostsStore else { return }
        if split.trip != trip { bringTrip(trip) }
        var split = self.split
        inspectorHidden = false
        if let at = split.inspector.lastIndex(of: level) { split.inspector = Array(split.inspector[...at]) } else { split.inspector.append(level) }
        if split.path != path { path = split.path }
    }

    /// The trip's Add Stop page for `day` as a level of the trip's stack (the compact layout's pushed list, DESIGN 2.5).
    public func openAddStop(trip: UUID, day: Int) {
        if split.trip != trip { bringTrip(trip) }
        var split = self.split
        inspectorHidden = false
        if case .addStop? = split.inspector.last { split.inspector.removeLast() }
        split.inspector.append(.addStop(trip: trip, day: day))
        path = split.path
    }

    /// Summary's Add Price on an unpriced stay: that stop's card over the trip, and a request for its Stay module's Total to take focus.
    public func addStayPrice(trip: UUID, stop: UUID) {
        guard hasCostsStore else { return }
        showStop(trip: trip, stop: stop)
        stayPriceStop = stop
        stayPriceRequest += 1
    }

    /// Trip Settings for the trip, as a sheet (the trip's name line, its More menu).
    public func openTripSettings(trip: UUID) {
        guard hasCostsStore else { return }
        panelSheet = .tripSettings(tripID: trip)
    }

    /// The place editor for a place of the library, as a sheet (the place card's More menu, Edit Place).
    public func openPlaceEditor(_ place: UUID) {
        panelSheet = .placeEditor(place: place)
    }

    /// The vehicle sheet: the form of the Garage vehicle `id`, or the EPA picker when nil.
    public func openVehicleSheet(editing id: UUID?, chooseFor trip: UUID? = nil) {
        guard hasCostsStore else { return }
        panelSheet = .vehicle(editing: id, chooseFor: trip)
    }

    /// A stop's detail on top of its trip; the stack gets the trip too when it is not the open one (one trip is open at a time).
    public func showStop(trip: UUID, stop: UUID) {
        if split.trip != trip { bringTrip(trip) }
        var split = self.split
        inspectorHidden = false
        if split.inspector.last == .stop(trip: trip, stop: stop) { return }
        if case .stop? = split.inspector.last { split.inspector.removeLast() }
        split.inspector.append(.stop(trip: trip, stop: stop))
        path = split.path
    }

    /// See All Trips and See All Saved Places.
    public func showAllTrips() { closeFloatingCard(); path.append(.allTrips) }
    public func showAllSavedPlaces() { closeFloatingCard(); path.append(.savedPlaces) }

    /// Start Trip: Go becomes the root and the sheet drops to the tray (small).
    public func startGo() {
        guard goIsHosted() else { return }
        root = .go
        path = []
        detent = .small
    }

    /// End Trip: Home is the root again.
    public func endGo() {
        root = .home
        path = []
    }

    /// The Go tray's Search button: Home pushed on top of the tray.
    public func showHomeOverGo() {
        guard root == .go, !path.contains(.home) else { return }
        path = [.home]
    }

    /// Back: removes exactly one level. At the root there is nothing to remove.
    public func back() {
        if !path.isEmpty { path.removeLast() }
    }

    /// Back from `level`, which is one stack's own Back: that level and whatever is pushed over it in the same stack (`PanelPathSplit`
    /// decides which stack a level is in), and nothing of the other stack. Back from the open trip closes it and its stops. On the phone,
    /// whose one stack is the whole path, this is `back()` for its top level.
    public func back(from level: PanelRoute?) {
        guard let level else { return back() }
        var split = self.split
        split.pop(from: level)
        if split.path != path { path = split.path }
    }

    /// Sets the panel to `state` at launch (`-IterPanel`), with `detent` over the state's own (`-IterSheetDetent`). The caller
    /// supplies what only it can find: the first trip for `.trip`, the selected place for `.place`. A state whose id is missing
    /// falls back to Home. `.place` with `hasQuery` sits on Results (Back returns to them); `.suggest` and `.results` assume the
    /// query is already in the model. `.go` makes Go the root (small, the tray's height) with nothing pushed.
    public func apply(_ state: PanelState, detent override: PanelDetent? = nil, hasQuery: Bool = false, tripID: UUID? = nil, placeID: UUID? = nil,
                      sheet launchSheet: LaunchSheet? = nil, tripVehicleID: UUID? = nil) {
        root = .home
        path = []
        switch state {
        case .home: detent = .medium
        case .suggest: path = [.suggestions]; detent = .large
        case .results: path = [.results]; detent = .medium
        case .place:
            if let placeID { path = (hasQuery ? [.results] : []) + [.place(placeID)] }
            detent = .medium
        case .trip:
            if let tripID { path = [.trip(tripID)] }
            detent = .medium
        case .go: if goIsHosted() { root = .go; detent = .small } else { detent = .medium }   // nothing to run: Home
        // The road-trip states need the container's costs store: without one `garage` is Home and `vehicle` and `summary` are the plain trip.
        case .garage:
            if hasCostsStore, garageLivesInSettings { settingsGarageRequest += 1; detent = .medium }
            else if hasCostsStore { path = [.garage]; detent = .large } else { detent = .medium }
        case .vehicle, .summary:
            if let tripID {
                path = [.trip(tripID)]
                if hasCostsStore { path.append(state == .vehicle ? .tripVehicle(tripID) : .tripSummary(tripID)) }
            }
            detent = .medium
        }
        if let override { detent = override }
        // `-IterSheet newTrip`: the New Trip sheet over the panel, with the place the panel opened (the card's "New Trip…") as its first stop.
        if case .newTrip? = launchSheet { sheet = .newTrip(templateID: nil, firstPlace: state == .place ? placeID : nil) }
        // `-IterSheet vehicle`: the trip's vehicle's form, or the picker when it has none. `-IterSheet tripSettings`: over the trip the panel opened.
        if case .vehicle? = launchSheet { openVehicleSheet(editing: tripVehicleID) }
        if case .tripSettings? = launchSheet, let tripID { openTripSettings(trip: tripID) }
        // `-IterSheet placeEditor`: the editor over the place the panel shows (`-IterPanel place`: the first saved place).
        if case .placeEditor? = launchSheet, state == .place, let placeID { openPlaceEditor(placeID) }
    }
}
