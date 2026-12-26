import SwiftUI
import IterFeatures
import IterModel
import IterScreens

/// What a window owns once (DESIGN.md 1.1), on the iPhone, the iPad and the Mac alike: the panel's models over one navigator, and the one
/// map session. The views read it; nothing here draws. The app's root (the default; `-IterShell old` shows the old shells instead) builds one of these from the app's container.
@MainActor
public final class Shell2 {
    public let models: PanelModels
    public let session = MapSession()
    /// Which page the open trip's content column shows at its root (the Mac): its overview, or the day chosen in the sidebar (`select`).
    public let column = TripColumn()
    /// The models a presented sheet holds, made when it is asked for and dropped when it closes (`shell2Sheets`).
    public private(set) var sheetModels: Shell2SheetModels!
    #if os(macOS)
    /// The Mac window's search focus rules, set by the window when it has its views (`shell2SearchFocus`). nil until then and on the other platforms.
    public var searchFocus: SearchFocusCoordinator?
    #endif
    public var navigator: AppNavigator { models.navigator }

    public init(container: AppContainer) {
        models = PanelModels(container: container, navigator: AppNavigator(), locale: container.options.clockLocale)
        sheetModels = Shell2SheetModels(models: models)
        applyLaunch(container.options)
    }

    /// The window's undo manager, given to the library so that an edit made here registers on it (section 8, Edit: the library's undo manager
    /// follows the key window; R14-3: an edit is undone in the window that made it). The store has one manager at a time, so a window calls
    /// this when it appears, when its manager changes and when it becomes key. A nil never replaces a manager that is there.
    public func adoptUndoManager(_ manager: UndoManager?) {
        guard let manager else { return }
        models.undoManager = manager   // this window's own, for its cost models: never the key window's
        sheetModels.adopt(undoManager: manager)
        guard models.library.undoManager !== manager else { return }
        models.library.undoManager = manager
    }

    /// `-IterPanel`, `-IterSheetDetent` and `-IterFindQuery`: the panel's state at launch (a place card is the first saved place). Without
    /// `-IterPanel` it launches at Home, medium (1.2). The Mac has no detent, so it does not read `-IterSheetDetent`.
    private func applyLaunch(_ options: LaunchOptions) {
        let state = options.panel ?? .home
        let library = models.library
        if let query = options.findQuery, [.suggest, .results, .place].contains(state) {
            models.find.text = query
            if state != .suggest { models.find.submit() }
        }
        #if os(macOS)
        let detent: PanelDetent? = nil
        #else
        let detent = options.sheetDetent
        #endif
        let tripID = library.trips.first { $0.name == SampleLibrary.tripName }?.id ?? library.trips.first?.id
        navigator.apply(state, detent: detent, hasQuery: options.findQuery != nil, tripID: tripID, placeID: library.homePlaces.first?.id,
                        sheet: options.sheet, tripVehicleID: tripID.flatMap { models.container.costsStore?.costingVehicle(forTrip: $0)?.id })
        // `-IterTripDay` and `-IterOpenStop`: the proof switches for the trip's day and a stop's card (1-based, as "Day 2" and a plate read).
        if state == .trip, let tripID = navigator.split.trip {
            let build = models.buildModel(for: tripID)
            if let day = options.tripDay {
                build.selectDay(day - 1)   // a day the trip does not have is ignored by the model
                if build.selectedDay == day - 1 { column.show(.day, of: tripID) }   // the day's own page, not the overview
            }
            if let n = options.openStop, build.stops.indices.contains(n - 1) {
                let stop = build.stops[n - 1]
                if options.tripDay == nil { build.selectStop(stop.id) }   // its day becomes the selected day, unless a day was asked for
                column.show(.day, of: tripID)   // a stop is pushed over its day's page
                models.selectStop(trip: tripID, stop: stop.id)
            }
        }
        navigator.inspectorHidden = options.inspector == false   // `-IterInspector NO`: the trip is open and its inspector starts hidden
        // The Mac has neither a Summary page nor a vehicle-chooser page: the launch states that ask for them (`-IterPanel summary`, `vehicle`) show the overview, with the Vehicle row's pop-up for the second.
        columnTopChanged(to: navigator.split.inspector.last)
    }

    /// The screen `-IterPanel` asked for has what it draws, so a render or a smoke run can be taken: the results are in (or, with no query,
    /// Results is its empty state, which is all it will ever draw), the card has its place, the trip its rows. Home and the tray are drawn
    /// as soon as they exist.
    public var isContentReady: Bool {
        switch navigator.top {
        // Ready is a finished search, or, with nothing searched for, the empty state (idle, no text). A failed or cancelled search is not
        // ready: the smoke run and the render wait for the screen they were asked for, and fail when it does not come.
        case .results?: models.find.phase == .finished || (models.find.phase == .idle && models.find.text.isEmpty)
        case .place?: models.find.card != nil
        case .trip?, .tripVehicle?: openTrip?.rows.isEmpty == false && (column.summaryAsked.map(figuresReady) ?? true)
        // Summary has its figures once the trip's cost model has opened and worked them out, and the trip's drives are in (a Day pane's Driving and
        // Distance read them: a shot taken before them shows dashes). The drives are fetched only by an open build model, which Summary's level opens,
        // so "no lookup pending" counts only once the model is open.
        case .tripSummary(let id)?: figuresReady(id)
        case .garage?: models.garageModel() != nil
        default: true
        }
    }

    /// The trip's figures are all in: its rows, its drives and its cost model's summary (the overview's Totals and a Day pane's Driving and Distance read them).
    private func figuresReady(_ id: UUID) -> Bool {
        openTrip?.rows.isEmpty == false && openTrip?.isOpen == true && openTrip?.isLoadingDrives == false && models.costsModel(for: id)?.summary != nil
    }

    /// A sheet closed from inside (a vehicle sheet's Add, Save, Cancel or Delete; Trip Settings' Done): the navigator's request and the sheet's drafts go.
    public func closePanelSheet() {
        navigator.panelSheet = nil
        sheetModels.reset()
    }

    /// Trip Settings' Current Location row (DESIGN R12-7): the device's fix saved as a library place that holds his coordinates and no geocoder name
    /// (1.7: nothing from Apple Maps), and its id; nil when there is no fix. The name is the row's own words.
    public func saveCurrentLocationAsPlace() async -> UUID? {
        guard let here = models.container.location.current else { return nil }
        return models.library.createPlace(name: CostsWords.currentLocation, coordinate: here, timeZoneIdentifier: models.deviceZone.identifier)
    }

    /// The open trip's model: the one trip on the panel's path (`PanelPathSplit.trip`), so the map, the title and the inspector agree.
    public var openTrip: BuildModel? { navigator.split.trip.map { models.buildModel(for: $0) } }

    /// One part of the navigator's path (`PanelPathSplit`) as a binding for a stack: a push or a pop is written back into the whole path,
    /// and nothing is written when the part did not change.
    public func levels(_ part: WritableKeyPath<PanelPathSplit, [PanelRoute]>) -> Binding<[PanelRoute]> {
        Binding(get: { self.navigator.split[keyPath: part] },
                set: { new in
                    var split = self.navigator.split
                    split[keyPath: part] = new
                    if split.path != self.navigator.path { self.navigator.path = split.path }
                })
    }
}

public extension LaunchOptions {
    /// `-IterClock 12|24`: the same units, the other clock (the panel's tests do the same). Without the switch, the system's.
    var clockLocale: Locale {
        switch clock {
        case .twelveHour?: Locale(identifier: "en_US")
        case .twentyFourHour?: Locale(identifier: "en_US@hours=h23")
        case nil: .autoupdatingCurrent
        }
    }
}
