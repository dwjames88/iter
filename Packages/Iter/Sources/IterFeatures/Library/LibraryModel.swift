import Foundation
import Observation
import IterModel
import IterSources
import IterStore
import IterConditions
import IterPlan
import IterSky

/// Everything the sidebar, All Trips and Saved Places read, and every library action. `@MainActor @Observable`; rows are
/// `Equatable` values rebuilt from the repositories whenever `LibraryStore.revision` moves (an observation hop, no polling
/// loop), and each property is assigned only when it changed, so a view that reads `pinnedTrips` is not invalidated by an
/// edit to a place.
///
/// Actions go through the repositories, which register one named undo step each on `LibraryStore.undoManager` (the shell
/// attaches its window's manager). Nothing here touches a `ModelContext`.
@MainActor @Observable
public final class LibraryModel {
    // MARK: Rows

    /// Every trip: upcoming and in-progress first (soonest first), then past ones (most recent first).
    public private(set) var trips: [TripRow] = []
    /// Pinned trips, in the order they were pinned.
    public private(set) var pinnedTrips: [TripRow] = []
    public private(set) var tripFolders: [FolderRow] = []
    /// Pinned trip folders.
    public private(set) var pinnedTripFolders: [FolderRow] = []
    /// The trip to feature: the soonest one that has not finished.
    public private(set) var nextTrip: TripRow?
    /// The Next Trip card's first stop and what the countdown counts to; nil when there is no next trip, or it has no stops the
    /// scheduler can time. Read from `IterPlan.Scheduler`, with the sun's own windows (`LightEngine`), so it is the number the builder
    /// shows for that stop.
    public private(set) var nextTripStart: NextTripStart?
    /// Saved and own places, most recently changed first; places changed at the same instant (a fixed clock, a bulk import, the
    /// sample seed) go by name, then id, so the order is the same on every launch.
    public private(set) var savedPlaces: [PlaceRow] = []
    /// What Home's Saved Places section lists (DESIGN.md 2.1): saved places only (your own spots stay under See All), pinned first, then
    /// the nearest by straight line from you (road times exist only for rows on view, and ordering by them would move rows as answers
    /// arrive; in the sample the two orders agree), then by name, then id. With no location: pinned, then name.
    public private(set) var homePlaces: [PlaceRow] = []
    public private(set) var pinnedPlaces: [PlaceRow] = []
    public private(set) var placeFolders: [FolderRow] = []
    public private(set) var pinnedPlaceFolders: [FolderRow] = []

    // MARK: Plumbing

    @ObservationIgnored private let store: LibraryStore
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let timeZone: TimeZone
    @ObservationIgnored private var observed = -1

    // Scores and drives for the rows on view (E19). The same `FindScoreSource` Find rows use and the same `RouteQueue`.
    @ObservationIgnored private let scoreSource: (any FindScoreSource)?
    @ObservationIgnored private let location: (any LocationProviding)?
    @ObservationIgnored private let routeQueue: RouteQueue?
    @ObservationIgnored private var baseSaved: [PlaceRow] = []
    @ObservationIgnored private var basePinned: [PlaceRow] = []
    @ObservationIgnored private var visible: Set<UUID> = []
    @ObservationIgnored private var scoreTargets: [UUID: ScoreTarget] = [:]
    @ObservationIgnored private var scores: [UUID: FindScore] = [:]
    @ObservationIgnored private var routes: [UUID: Route] = [:]
    /// Rows whose router answered nothing usable (they keep the labelled straight-line estimate); a test waits on it.
    @ObservationIgnored var failedRoutes: Set<UUID> = []
    @ObservationIgnored private var scoreGeneration = 0

    /// Which window and day the rows' chips ask for. The default is each place's own window on its next day (DESIGN.md E6).
    public var scoreTarget: FindScoreTarget = .next {
        didSet {
            guard scoreTarget != oldValue else { return }
            dropScores()
            requestVisible()
        }
    }

    /// - Parameters:
    ///   - now: the clock ("next trip" and "past" are decided against it, and so are the days on chips).
    ///   - timeZone: the zone "today" is read in (the device's by default).
    ///   - scores: where rows on view get their score. Nil: rows carry none.
    ///   - routing: the router for rows on view. Nil, or no `location`: rows carry no drive.
    ///   - location: where you are, for drives and for the order of `homePlaces`.
    ///   - routeWidth: how many routes may be in flight at once.
    public init(library: LibraryStore, now: @escaping @Sendable () -> Date = { Date() }, timeZone: TimeZone = .current,
                scores: (any FindScoreSource)? = nil, routing: (any RoutingProvider)? = nil, location: (any LocationProviding)? = nil,
                routeWidth: Int = 2) {
        store = library
        self.now = now
        self.timeZone = timeZone
        scoreSource = scores
        self.location = location
        routeQueue = routing.map { RouteQueue(routing: $0, width: routeWidth) }
        refresh()
        watch()
    }

    /// Today in the model's zone by the model's clock: what `TripRow.daysUntilStart(from:)` counts from.
    public var today: LocalDay { LocalDay(now(), in: timeZone) }

    /// The store's window undo manager (set by the shell).
    public var undoManager: UndoManager? {
        get { store.undoManager }
        set { store.undoManager = newValue }
    }

    /// Re-reads the rows if the store changed. Called by the observation hop and after every action; safe to call anytime.
    public func refresh() {
        guard observed != store.revision || observed < 0 else { return }
        observed = store.revision
        rebuild()
    }

    private func watch() {
        withObservationTracking {
            _ = store.revision
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.refresh()
                self?.watch()
            }
        }
    }

    /// The first `limit` names, each once (a trip that visits the same place on two days lists it once), in trip order.
    static func distinctNames(_ names: [String], limit: Int) -> [String] {
        var seen = Set<String>()
        return Array(names.filter { seen.insert($0).inserted }.prefix(limit))
    }

    private func rebuild() {
        let today = LocalDay(now(), in: timeZone)
        let tripRepo = store.trips, placeRepo = store.places, folderRepo = store.folders

        func row(_ t: TripRecord) -> TripRow {
            let ordered = t.orderedStops
            return TripRow(id: t.id, name: t.name, startDay: t.startDay, dayCount: t.dayCount, stopCount: ordered.count,
                           placeNames: Self.distinctNames(ordered.compactMap { $0.place?.name }, limit: 3), folderID: t.folder?.id,
                           isPinned: t.isPinned, updatedAt: t.updatedAt)
        }
        func row(_ p: PlaceRecord) -> PlaceRow {
            PlaceRow(id: p.id, name: p.name, locality: p.locality, category: p.category, coordinate: p.coordinate, origin: p.origin,
                     curatedID: p.curatedID, folderID: p.folder?.id, isPinned: p.isPinned, updatedAt: p.updatedAt, isSaved: p.isSaved)
        }

        let all = tripRepo.all().map(row)
        let upcoming = all.filter { $0.endDay >= today }.sorted { ($0.startDay, $0.name, $0.id.uuidString) < ($1.startDay, $1.name, $1.id.uuidString) }
        let past = all.filter { $0.endDay < today }.sorted { ($0.startDay, $0.name, $0.id.uuidString) > ($1.startDay, $1.name, $1.id.uuidString) }
        set(\.trips, upcoming + past)
        set(\.nextTrip, upcoming.first)
        set(\.nextTripStart, upcoming.first.flatMap(startOfTrip))
        set(\.pinnedTrips, tripRepo.pinned().map(row))

        let tripFolderRows = folderRepo.list(kind: .trips).map {
            FolderRow(id: $0.id, name: $0.name, kind: .trips, count: ($0.trips ?? []).count, isPinned: $0.isPinned)
        }
        set(\.tripFolders, tripFolderRows)
        set(\.pinnedTripFolders, folderRepo.pinned(kind: .trips).compactMap { p in tripFolderRows.first { $0.id == p.id } })

        baseSaved = placeRepo.savedPlaces().map(row).sorted(by: Self.recentlyChanged)
        basePinned = placeRepo.pinned().map(row)
        forgetChangedPlaces()
        applyPlaceOverlay()
        let placeFolderRows = folderRepo.list(kind: .locations).map {
            FolderRow(id: $0.id, name: $0.name, kind: .locations, count: placeRepo.savedPlaces(in: $0).count, isPinned: $0.isPinned)
        }
        set(\.placeFolders, placeFolderRows)
        set(\.pinnedPlaceFolders, folderRepo.pinned(kind: .locations).compactMap { p in placeFolderRows.first { $0.id == p.id } })
    }

    /// The first stop of a trip as the scheduler times it. Windows come from the light engine for each light stop's own place and day;
    /// a drive from the trip's start place is `Leg.estimate` (straight line × 1.3 at 70 km/h, what the sample router answers), so
    /// `driveIsEstimate` says so. With no start place no leg is needed and nothing here is an estimate.
    private func startOfTrip(_ row: TripRow) -> NextTripStart? {
        guard let record = store.trips.trip(id: row.id) else { return nil }
        let trip = record.value()
        let start = trip.startPlaceID.flatMap { store.places.value(id: $0) }
        let at = now()
        var windows: SessionWindows = [:]
        var coordinates: [UUID: Coordinate] = [:]
        for stop in trip.stops {
            coordinates[stop.id] = stop.place.coordinate
            guard stop.kind == .light else { continue }
            let light = FindScore.engine.dayLight(for: stop.place, on: trip.day(stop.dayIndex), inputs: nil, unavailable: [], now: at)
            if let span = light.window(stop.session)?.span { windows[stop.id] = span }
        }
        if let start { coordinates[start.id] = start.coordinate }
        let scheduler = Scheduler()
        var legs: [LegKey: Leg] = [:]
        for pair in scheduler.legPairsNeeded(for: trip, start: start, windows: windows) {
            guard let a = coordinates[pair.from], let b = coordinates[pair.to] else { continue }
            legs[pair] = Leg.estimate(from: a, to: b)
        }
        let schedule = scheduler.schedule(trip: trip, start: start, windows: windows, legs: legs)
        guard let first = schedule.stops.first, let stop = trip.stops.first(where: { $0.id == first.stopID }) else { return nil }
        let counts: NextTripStart.Counts = start != nil && first.leaveBy != nil ? .leave : .firstStop
        return NextTripStart(tripID: row.id, stopID: stop.id, placeID: stop.place.id, stopName: stop.place.name, zoneIdentifier: stop.place.timeZoneIdentifier,
                             arriveBy: first.arriveBy, leaveBy: first.leaveBy, counts: counts, target: counts == .leave ? first.leaveBy : first.arriveBy,
                             driveIsEstimate: start != nil && first.legFromPrevious?.isEstimate == true)
    }

    /// Assigns only a changed value, so the observation registrar does not fire for an identical rebuild.
    private func set<V: Equatable>(_ keyPath: ReferenceWritableKeyPath<LibraryModel, V>, _ value: V) {
        if self[keyPath: keyPath] != value { self[keyPath: keyPath] = value }
    }

    /// Runs one action as one undo group when the manager does not group by run-loop event itself (a manager with
    /// `groupsByEvent` true already makes each user event one step; this changes nothing for it).
    private func act<T>(_ body: () -> T) -> T {
        guard let manager = store.undoManager, !manager.groupsByEvent else { return body() }
        manager.beginUndoGrouping()
        defer { manager.endUndoGrouping() }
        return body()
    }

    // MARK: Place order

    /// Most recently changed first; the same instant goes by name, then id (never by the random ids alone).
    static func recentlyChanged(_ a: PlaceRow, _ b: PlaceRow) -> Bool {
        if a.updatedAt != b.updatedAt { return a.updatedAt > b.updatedAt }
        return byNameThenID(a, b)
    }

    static func byNameThenID(_ a: PlaceRow, _ b: PlaceRow) -> Bool {
        switch a.name.localizedStandardCompare(b.name) {
        case .orderedAscending: return true
        case .orderedDescending: return false
        case .orderedSame: return a.id.uuidString < b.id.uuidString
        }
    }

    /// Home's order: pinned first, then nearest by straight line from `here`, then name, then id.
    static func homeOrder(_ rows: [PlaceRow], from here: Coordinate?) -> [PlaceRow] {
        func metres(_ row: PlaceRow) -> Double { here.map { row.coordinate.distance(to: $0) } ?? 0 }
        return rows.sorted { a, b in
            if a.isPinned != b.isPinned { return a.isPinned }
            let (da, db) = (metres(a), metres(b))
            if da != db { return da < db }
            return byNameThenID(a, b)
        }
    }

    // MARK: Scores and drives for the rows on view (E19)

    /// Tells the model which place rows are on screen (their ids). Their scores are asked for at on-screen priority, once each, and
    /// their drives are routed from where you are; rows not on view are neither asked for nor routed. Call it as the list scrolls.
    public func setVisiblePlaces(_ ids: Set<UUID>) {
        guard ids != visible else { return }
        visible = ids
        requestVisible()
    }

    /// Where you are changed: the order of `homePlaces` and the drives are worked out again from the new place.
    public func locationDidChange() {
        routes = [:]
        failedRoutes = []
        requestVisible()
        applyPlaceOverlay()
    }

    /// Looks again at which day "next" means after the clock moved (a window ended); call it from a screen's minute tick.
    public func refreshScoreDays() {
        var moved = false
        for (id, target) in scoreTargets {
            guard let place = store.places.value(id: id) else { continue }
            let slot = scoreSlot(for: place)
            guard slot.day != target.day || slot.kind != target.kind else { continue }
            scoreSource?.cancel(id, day: target.day)
            scoreTargets[id] = nil
            scores[id] = nil
            moved = true
        }
        if moved { requestVisible() }
    }

    /// The window and day a place is scored for: `scoreTarget` read at the place itself, in its own zone, by the model's clock. The
    /// default (each place's own window, "next") leaves the window nil and finds the place's own next day.
    private func scoreSlot(for place: Place) -> (day: LocalDay, kind: LightWindowKind?) {
        let r = scoreTarget.resolve(center: place.coordinate, zone: place.timeZone, now: now())
        return (r.day ?? FindScore.nextDay(for: place, kind: r.window, now: now()), r.window)
    }

    private func dropScores() {
        scoreGeneration += 1
        if let scoreSource { for (id, target) in scoreTargets { scoreSource.cancel(id, day: target.day) } }
        scoreTargets = [:]
        scores = [:]
        applyPlaceOverlay()
    }

    /// An edited place is no longer the place its score and route were for.
    private func forgetChangedPlaces() {
        for (id, target) in scoreTargets where store.places.value(id: id) != target.place {
            scoreSource?.cancel(id, day: target.day)
            scoreTargets[id] = nil
            scores[id] = nil
            routes[id] = nil
            failedRoutes.remove(id)
        }
    }

    private func requestVisible() {
        if let scoreSource {
            var shown: Set<UUID> = []
            for id in visible {
                guard let place = store.places.value(id: id) else { continue }
                shown.insert(id)
                let slot = scoreSlot(for: place)
                guard scoreTargets[id]?.day != slot.day || scoreTargets[id]?.kind != slot.kind else { continue }
                scoreTargets[id] = ScoreTarget(place: place, day: slot.day, kind: slot.kind, zoneIsEstimate: PlaceZone.isFixedOffset(place.timeZoneIdentifier))
                scores[id] = nil
                scoreSource.request(place, day: slot.day, priority: .onScreen)
            }
            if !shown.isEmpty { scoreSource.setVisible(shown) }
            observeScores()
        }
        if let routeQueue, let origin = location?.current {
            let targets: [(id: String, destination: Coordinate)] = visible.sorted { $0.uuidString < $1.uuidString }.compactMap { id in
                guard routes[id] == nil, !failedRoutes.contains(id), let place = store.places.value(id: id) else { return nil }
                return (id.uuidString, place.coordinate)
            }
            routeQueue.fetch(targets, from: origin, departing: now()) { [weak self] key, route in
                guard let self, let id = UUID(uuidString: key) else { return }
                if let route, route.seconds > 0 { self.routes[id] = route } else { self.failedRoutes.insert(id) }
                self.applyPlaceOverlay()
            }
        }
        applyPlaceOverlay()
    }

    private func observeScores() {
        guard let source = scoreSource, !scoreTargets.isEmpty else { return }
        scoreGeneration += 1
        watchScores(source, generation: scoreGeneration)
    }

    private func watchScores(_ source: any FindScoreSource, generation: Int) {
        guard scoreGeneration == generation, !scoreTargets.isEmpty else { return }
        let targets = scoreTargets
        let states = withObservationTracking({
            targets.mapValues { source.state(for: $0.place.id, day: $0.day) }
        }, onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, let source = self.scoreSource else { return }
                self.watchScores(source, generation: generation)
            }
        })
        let at = now()
        var changed = false
        for (id, state) in states {
            guard let target = targets[id] else { continue }
            let next = FindScore.make(state: state, place: target.place, now: at, day: target.day, kind: target.kind, zoneIsEstimate: target.zoneIsEstimate)
            if scores[id] != next { scores[id] = next; changed = true }
        }
        if changed { applyPlaceOverlay() }
    }

    /// The rows as the store has them, with the scores and drives held for them, in each list's order.
    private func applyPlaceOverlay() {
        let here = location?.current
        func overlaid(_ row: PlaceRow) -> PlaceRow {
            var r = row
            r.score = scores[row.id]
            if let route = routes[row.id] {
                r.drive = DriveTime(route: route)
            } else if visible.contains(row.id), let here, routeQueue != nil {
                r.drive = DriveTime(straightLineKm: here.distance(to: row.coordinate) / 1000)
            }
            return r
        }
        set(\.savedPlaces, baseSaved.map(overlaid))
        set(\.homePlaces, Self.homeOrder(baseSaved.filter { $0.origin != .user }, from: here).map(overlaid))
        set(\.pinnedPlaces, basePinned.map(overlaid))
    }

    // MARK: Lookups

    public func trips(in folderID: UUID?) -> [TripRow] { trips.filter { $0.folderID == folderID } }
    public func places(in folderID: UUID?) -> [PlaceRow] { savedPlaces.filter { $0.folderID == folderID } }
    public func tripRow(id: UUID) -> TripRow? { trips.first { $0.id == id } }
    public func placeRow(id: UUID) -> PlaceRow? { savedPlaces.first { $0.id == id } }
    /// The place as a value (for opening its page or Conditions).
    public func place(id: UUID) -> Place? { store.places.value(id: id) }
    public func trip(id: UUID) -> Trip? { store.trips.value(id: id) }

    // MARK: Trips

    /// A new empty trip.
    @discardableResult
    public func createTrip(name: String, startDay: LocalDay, dayCount: Int) -> UUID {
        defer { refresh() }
        return act { store.trips.create(name: name, startDay: startDay, dayCount: dayCount) }.id
    }

    /// A new trip from a template ("canyon-country"). nil for an unknown template.
    @discardableResult
    public func createTrip(templateID: String, startDay: LocalDay) -> UUID? {
        guard let template = TripTemplates.template(id: templateID) else { return nil }
        defer { refresh() }
        return act { store.trips.create(from: template, startDay: startDay) }.id
    }

    /// Adds a place (already in the library) as a stop on `day` of a trip: what New Trip does with a first place. One undo step.
    /// Returns the stop's id; nil when the trip or place is unknown.
    @discardableResult
    public func addStop(placeID: UUID, toTrip tripID: UUID, day: Int = 0) -> UUID? {
        guard let record = store.trips.trip(id: tripID), let place = store.places.value(id: placeID) else { return nil }
        defer { refresh() }
        return act { store.trips.addStop(place, to: record, day: day, session: nil, at: nil) }.id
    }

    public func renameTrip(_ id: UUID, to name: String) {
        guard let record = store.trips.trip(id: id) else { return }
        act { store.trips.rename(record, to: name) }
        refresh()
    }

    @discardableResult
    public func duplicateTrip(_ id: UUID) -> UUID? {
        guard let record = store.trips.trip(id: id) else { return nil }
        defer { refresh() }
        return act { store.trips.duplicate(record) }.id
    }

    public func deleteTrip(_ id: UUID) {
        guard let record = store.trips.trip(id: id) else { return }
        act { store.trips.delete(record) }
        refresh()
    }

    public func setTripPinned(_ id: UUID, _ pinned: Bool) {
        guard let record = store.trips.trip(id: id) else { return }
        act { store.trips.setPinned(record, pinned) }
        refresh()
    }

    /// Files trips in a folder (nil = unfiled) at `index` (a position in the destination as it is now; nil = end). This is
    /// what a drop on a folder or between rows calls.
    public func moveTrips(_ ids: [UUID], to folderID: UUID?, index: Int? = nil) {
        let records = ids.compactMap { store.trips.trip(id: $0) }
        let folder = folderID.flatMap { store.folders.folder(id: $0) }
        if folderID != nil, folder == nil { return }
        act { store.folders.moveTrips(records, to: folder, index: index) }
        refresh()
    }

    // MARK: Places

    /// Saves a place (a discovered or catalogue one) to Saved Places.
    public func savePlace(_ place: Place) {
        act { store.places.setSaved(place, true) }
        refresh()
    }

    public func unsavePlace(_ place: Place) {
        act { store.places.setSaved(place, false) }
        refresh()
    }

    public func isSaved(_ place: Place) -> Bool { store.places.isSaved(place) }

    /// Adds a place as a stop on a day of an existing trip (`day` is zero-based; the store saves the place with the stop).
    @discardableResult
    public func addPlace(_ place: Place, toTrip tripID: UUID, day: Int = 0) -> Bool {
        guard let record = store.trips.trip(id: tripID) else { return false }
        act { store.trips.addStop(place, to: record, day: day) }
        refresh()
        return true
    }

    /// Adds a place of your own (a pin you placed).
    @discardableResult
    public func createPlace(name: String, locality: String = "", coordinate: Coordinate, timeZoneIdentifier: String,
                            category: PlaceCategory = .landscape, notes: String = "") -> UUID {
        defer { refresh() }
        return act {
            store.places.createUserSpot(name: name, locality: locality, coordinate: coordinate,
                                        timeZoneIdentifier: timeZoneIdentifier, category: category, notes: notes)
        }.id
    }

    public func deletePlace(_ id: UUID) {
        guard let record = store.places.place(id: id) else { return }
        act { store.places.deletePlace(record) }
        refresh()
    }

    public func setPlacePinned(_ id: UUID, _ pinned: Bool) {
        guard let record = store.places.place(id: id) else { return }
        act { store.places.setPinned(record, pinned) }
        refresh()
    }

    /// What the place editor (⌘E) starts from. nil when there is no such saved or own place.
    public func placeEdit(id: UUID) -> PlaceEdit? { store.places.place(id: id).map(PlaceEdit.init) }

    /// Whether the place's own facts (coordinate, category, light, walk-in, tags) are the user's to edit; false for a
    /// catalogue place, whose editor shows them read-only.
    public func editsFacts(id: UUID) -> Bool { store.places.place(id: id).map { PlaceEdit.editsFacts(of: $0.origin) } ?? false }

    /// Applies the editor's value as one undo step. False when nothing changed.
    @discardableResult
    public func editPlace(id: UUID, _ edit: PlaceEdit) -> Bool {
        guard let record = store.places.place(id: id) else { return false }
        defer { refresh() }
        return act { store.places.editPlace(record, edit) }
    }

    /// Files places in a location folder (nil = unfiled) at `index`.
    public func movePlaces(_ ids: [UUID], to folderID: UUID?, index: Int? = nil) {
        let records = ids.compactMap { store.places.place(id: $0) }
        let folder = folderID.flatMap { store.folders.folder(id: $0) }
        if folderID != nil, folder == nil { return }
        act { store.folders.movePlaces(records, to: folder, index: index) }
        refresh()
    }

    // MARK: Folders

    /// A new folder, optionally holding the given trips (a trips folder) or places (a locations folder).
    @discardableResult
    public func createFolder(name: String, kind: FolderKind, containing ids: [UUID] = []) -> UUID {
        defer { refresh() }
        switch kind {
        case .trips: return act { store.folders.create(name: name, kind: kind, trips: ids.compactMap { store.trips.trip(id: $0) }) }.id
        case .locations: return act { store.folders.create(name: name, kind: kind, places: ids.compactMap { store.places.place(id: $0) }) }.id
        }
    }

    public func renameFolder(_ id: UUID, to name: String) {
        guard let folder = store.folders.folder(id: id) else { return }
        act { store.folders.rename(folder, to: name) }
        refresh()
    }

    /// Deletes a folder; its contents move out to the top level, they are not deleted.
    public func deleteFolder(_ id: UUID) {
        guard let folder = store.folders.folder(id: id) else { return }
        act { store.folders.delete(folder) }
        refresh()
    }

    public func setFolderPinned(_ id: UUID, _ pinned: Bool) {
        guard let folder = store.folders.folder(id: id) else { return }
        act { store.folders.setPinned(folder, pinned) }
        refresh()
    }

    // MARK: Import and export

    /// Imports `.iter` bytes. A v2 file merges by id (the newer edit wins; deletions carry over) unless `asCopy`; a v1 file
    /// has no ids to merge by and is always added as a new trip. One undo step.
    /// - Throws: `ITERFileError` when the bytes are not a readable `.iter` file.
    @discardableResult
    public func importLibrary(_ data: Data, asCopy: Bool = false) throws -> ImportSummary {
        let file = try ITERFile.read(data)
        defer { refresh() }
        switch file {
        case .v1:
            let added = act { store.importAsCopy(file) }
            return ImportSummary(formatVersion: 1, asCopy: true, tripsAdded: added.count, tripsUpdated: 0, tripsRemoved: 0,
                                 placesAdded: 0, foldersAdded: 0)
        case .v2(let v2):
            // Counted before the import: only a trip or stop already here keeps its own costs.
            let unreadable = v2.unreadableCosts
            let keptTrips = asCopy ? 0 : unreadable.tripIDs.filter { store.trips.trip(id: $0) != nil }.count
            let keptStops = asCopy ? 0 : unreadable.stopIDs.filter { store.costs.stop($0) != nil }.count
            if asCopy {
                let before = Set(store.trips.all().map(\.id))
                let added = act { store.importAsCopy(file) }
                return ImportSummary(formatVersion: 2, asCopy: true, tripsAdded: added.filter { !before.contains($0.id) }.count,
                                     tripsUpdated: 0, tripsRemoved: 0, placesAdded: 0, foldersAdded: 0,
                                     tripsWithUnreadableCosts: unreadable.trips, stopsWithUnreadableCosts: unreadable.stops)
            }
            let plan = act { store.importMerging(v2) }
            return ImportSummary(formatVersion: 2, asCopy: false, tripsAdded: plan.trips.inserts.count, tripsUpdated: plan.trips.updates.count,
                                 tripsRemoved: plan.trips.deletes.count, placesAdded: plan.places.inserts.count, foldersAdded: plan.folders.inserts.count,
                                 tripsWithUnreadableCosts: unreadable.trips, stopsWithUnreadableCosts: unreadable.stops,
                                 tripsThatKeptTheirCosts: keptTrips, stopsThatKeptTheirCosts: keptStops)
        }
    }

    /// The whole library as a v2 `.iter` file.
    public func exportLibrary() throws -> ExportedLibrary {
        ExportedLibrary(data: try store.exportLibrary().encoded(), suggestedFileName: "Iter Library.iter")
    }

    /// One trip as a v2 `.iter` file named after the trip, in the form the caller names: `.complete` only for his own devices.
    public func exportTrip(_ id: UUID, form: ITERFileV2.TripForm) throws -> ExportedLibrary? {
        guard let file = store.exportV2(tripID: id, form: form), let trip = store.trips.value(id: id) else { return nil }
        return ExportedLibrary(data: try file.encoded(), suggestedFileName: ITERFileInfo.suggestedFileName(forTripNamed: trip.name))
    }
}

extension AppContainer {
    /// The library model of the new panel: the same model as `libraryModel(timeZone:)`, wired with the container's score source, router
    /// and location, so the rows a screen puts on view (`setVisiblePlaces(_:)`) carry a score and a drive (DESIGN.md E19). The old shells
    /// keep `libraryModel(timeZone:)`, which has none.
    public func makeLibraryModel(timeZone: TimeZone = .current) -> LibraryModel {
        LibraryModel(library: library, now: now, timeZone: timeZone, scores: StoreFindScores(conditions), routing: routing, location: location)
    }
}
