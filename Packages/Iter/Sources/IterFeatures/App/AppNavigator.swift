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

/// Cross-screen navigation and requests, shared by the Mac shell and the iOS shells. Screens read it from the environment
/// and ask; the shell owns presentation (sheets, focus, windows). Not persisted itself: the shell restores `route`.
@MainActor @Observable
public final class AppNavigator {
    /// What the detail area shows (the sidebar selection on the Mac).
    public var route: AppRoute?
    /// A sheet the shell should present.
    public var sheet: AppSheet?
    /// Bumped to ask the Find screen to focus its search field (⌘F).
    public private(set) var searchFocusRequest = 0
    /// Bumped to ask Find to run Search Here (⇧⌘F).
    public private(set) var searchHereRequest = 0
    /// Bumped to ask Find to enter Add Spot (drop a pin) mode (⇧⌘N).
    public private(set) var addSpotRequest = 0

    // MARK: The new panel (E13). The old shell never reads these.

    /// What sits at the bottom of the panel: Home, or the Go tray while a trip runs.
    public var root: PanelRoot = .home
    /// The levels pushed over `root`, bottom first. Empty is the root itself. The sheet's `NavigationStack(path:)` and the
    /// Mac and iPad sidebar bind to it; Back removes exactly one level and swiping the sheet never touches it.
    public var path: [PanelRoute] = []
    /// The iPhone sheet's height. Launch is medium; the methods below move it by the rules of DESIGN.md 1.2, and the user's own
    /// drag writes it directly and is never overridden afterwards (nothing here sets it except on those events).
    public var detent: PanelDetent = .medium
    /// The sidebar is hidden and a place card cannot float over the map: the split puts the cards in the inspector's stack, never in the
    /// hidden sidebar's (DESIGN.md 1.3, 1.4). The wide shells set it from their layout; it only matters while a trip is open.
    public var cardsInInspector = false

    public init(route: AppRoute? = .find) { self.route = route }

    public func open(_ route: AppRoute) { self.route = route }
    public func present(_ sheet: AppSheet) { self.sheet = sheet }
    public func focusSearch() { route = .find; searchFocusRequest += 1 }
    public func searchHere() { route = .find; searchHereRequest += 1 }
    public func addSpot() { route = .find; addSpotRequest += 1 }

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
        if sidebarTop != .suggestions { path.append(.suggestions) }
        if detent != .large { detent = .large }
    }

    /// Return, or tapping the Ask row: Results replaces Suggestions (or lands on top of Home) and the sheet goes medium.
    public func showResults() {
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

    /// The field's clear button, Esc, or the text emptied: on Results that ends the search; anywhere else (Suggestions) only the text goes
    /// and the list stays up for the next try.
    public func clearSearchField(_ find: FindModel) {
        if sidebarTop == .results { clearSearch(find) } else if !find.text.isEmpty { find.text = "" }
    }

    /// A place card from a row (medium) or from a pin (the detent does not change: small stays small and shows the name).
    /// A Suggestions level is transient and is replaced; Results stays underneath, so Back returns to it.
    public func showPlace(_ id: UUID, fromPin: Bool = false) {
        if sidebarTop == .suggestions, let index = path.lastIndex(of: .suggestions) { path.remove(at: index) }
        let split = self.split
        if split.sidebar.last != .place(id), split.inspector.last != .place(id) { path.append(.place(id)) }
        if !fromPin { detent = .medium }
    }

    /// Opens a trip from Home (medium).
    public func showTrip(_ id: UUID) {
        path.append(.trip(id))
        detent = .medium
    }

    /// A stop's detail on top of its trip; the stack gets the trip too when it is not already the level below.
    public func showStop(trip: UUID, stop: UUID) {
        if !path.contains(.trip(trip)) { path.append(.trip(trip)) }
        var split = self.split
        if split.inspector.last == .stop(trip: trip, stop: stop) { return }
        if case .stop? = split.inspector.last { split.inspector.removeLast() }
        split.inspector.append(.stop(trip: trip, stop: stop))
        path = split.path
    }

    /// See All Trips and See All Saved Places.
    public func showAllTrips() { path.append(.allTrips) }
    public func showAllSavedPlaces() { path.append(.savedPlaces) }

    /// Start Trip: Go becomes the root and the sheet drops to the tray (small).
    public func startGo() {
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
    public func apply(_ state: PanelState, detent override: PanelDetent? = nil, hasQuery: Bool = false, tripID: UUID? = nil, placeID: UUID? = nil) {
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
        case .go: root = .go; detent = .small
        }
        if let override { detent = override }
    }
}
