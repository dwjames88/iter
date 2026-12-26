import SwiftUI
import IterFeatures
import IterModel
import IterUI

/// How the Add Stop list is shown: the pushed page (compact width, the iPhone) or a popover over the row (regular width: the Mac and the iPad), chosen by the size class
/// in the shared timeline and never by platform (DESIGN 2.5, Add Stop).
enum AddStopPresentation: Equatable, Sendable {
    case page, popover

    /// The Mac reports no size class: it is regular.
    static func forSizeClass(_ sizeClass: UserInterfaceSizeClass?) -> AddStopPresentation { sizeClass == .compact ? .page : .popover }
}

/// What a person can do to a trip's stops, as values: a test runs each without drawing, and every layout that shows the trip (the sheet, the sidebar, the inspector, and the
/// Mac's day page after it) calls these and nothing else (G-A, the one structural rule). Every edit is the library's own, so each is one undo step through the window's
/// undo manager, and each works in a live library as in a sample one (none needs the costs store).
@MainActor struct TripEditActions {
    let models: PanelModels
    let tripID: UUID

    var model: BuildModel { models.buildModel(for: tripID) }
    private var navigator: AppNavigator { models.navigator }

    // MARK: Add Stop

    /// The Add Stop row was tapped: the compact layout pushes the page (the navigator's level); the regular layouts show a popover from the row, which is the row's own
    /// state, so nothing is pushed and the presentation is returned for the row to act on.
    @discardableResult
    func beginAddStop(day: Int, sizeClass: UserInterfaceSizeClass?) -> AddStopPresentation {
        let presentation = AddStopPresentation.forSizeClass(sizeClass)
        if presentation == .page { navigator.openAddStop(trip: tripID, day: day) }
        return presentation
    }

    /// A saved place joins `day` as its last stop, with its best light session; its drive is looked up at once. One undo step, "Add Stop".
    @discardableResult
    func addStop(_ place: Place, day: Int) -> UUID? { model.addStop(place, day: day) }

    /// The page's tap on a place: the stop is added and the page goes back to the trip (a popover is the row's, and the page closes it).
    @discardableResult
    func add(_ place: Place, day: Int, from presentation: AddStopPresentation) -> UUID? {
        let id = addStop(place, day: day)
        if id != nil, presentation == .page { navigator.back(from: .addStop(trip: tripID, day: day)) }
        return id
    }

    /// The page's Search… row: the page goes, and what was typed (nothing, or the words the saved places did not match) is the map search; the place it finds joins the trip
    /// through its card's Add to Trip.
    func searchMap(query: String, day: Int, from presentation: AddStopPresentation) {
        if presentation == .page { navigator.back(from: .addStop(trip: tripID, day: day)) }
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if words.isEmpty {
            navigator.beginSearch()
        } else {
            models.find.text = words
            navigator.submitSearch(models.find)
        }
    }
}

/// A move on a stop, as the context menu, the keys, VoiceOver's actions and the drag all name it.
enum StopEdit: Hashable, Sendable {
    case moveUp, moveDown
    /// Another day of the trip, by its 0-based index.
    case moveToDay(Int)
    case remove
}

/// What one stop drags as: the trip and the stop, in the app only.
struct StopDrag: Codable, Transferable, Hashable, Sendable {
    var trip: UUID
    var stop: UUID

    static var transferRepresentation: some TransferRepresentation { CodableRepresentation(contentType: .json) }
}

/// Which half of a stop's card a drop landed on: the upper half puts the dragged stop before it, the lower half after it.
enum DropSide: Equatable {
    case before, after

    /// `y` is the drop's place in the card's own space (`dropDestination` hands it over), `height` the card's. A card not measured yet, or a point above it, is the upper half.
    static func side(atY y: CGFloat, height: CGFloat) -> DropSide { height > 0 && y >= height / 2 ? .after : .before }
}

extension TripEditActions {
    /// Where a stop stands: its day (0-based), its place in the day's order and the day's count.
    struct Position: Equatable { var day: Int; var index: Int; var count: Int }

    /// The words of the moves: the menu's own, VoiceOver's actions (DESIGN 9) and the undo steps' names.
    enum Words {
        static var moveUp: String { String(localized: "Move Up") }
        static var moveDown: String { String(localized: "Move Down") }
        static var moveToDay: String { String(localized: "Move to Day") }
        static var remove: String { String(localized: "Remove from Trip") }
    }

    /// The stops of each day in the order the timeline shows them (skipped ones in their place), by the day's 0-based index.
    func stopIDsByDay() -> [Int: [UUID]] {
        var out: [Int: [UUID]] = [:]
        for row in model.rows { if case .stop(let s) = row.kind { out[row.day, default: []].append(s.id) } }
        return out
    }

    func position(of stop: UUID) -> Position? {
        for (day, ids) in stopIDsByDay() { if let index = ids.firstIndex(of: stop) { return Position(day: day, index: index, count: ids.count) } }
        return nil
    }

    /// The moves a stop's menu offers, in the menu's order: absent ones are absent, not greyed. Move Up needs a stop before it in the day, Move Down one after, Move to Day
    /// lists every other day of the trip, and Remove from Trip is last.
    func edits(for stop: UUID) -> [StopEdit] {
        guard let p = position(of: stop) else { return [] }
        var out: [StopEdit] = []
        if p.index > 0 { out.append(.moveUp) }
        if p.index < p.count - 1 { out.append(.moveDown) }
        out += model.dayItems.map(\.index).filter { $0 != p.day }.map { StopEdit.moveToDay($0) }
        out.append(.remove)
        return out
    }

    /// The strip's title of a day ("Wed 9"), the one the Move to Day menu lists the day by.
    func dayTitle(_ day: Int, locale: Locale) -> String? {
        guard let item = model.dayItems.first(where: { $0.index == day }) else { return nil }
        return "\(TimeText.weekday(item.date, locale: locale)) \(TimeText.dayNumber(item.date, locale: locale))"
    }

    @discardableResult
    func perform(_ edit: StopEdit, on stop: UUID) -> Bool {
        switch edit {
        case .moveUp: moveUp(stop)
        case .moveDown: moveDown(stop)
        case .moveToDay(let day): move(stop, toDay: day)
        case .remove: removeFromTrip(stop)
        }
    }

    @discardableResult
    func moveUp(_ stop: UUID) -> Bool {
        guard let p = position(of: stop), p.index > 0 else { return false }
        step(Words.moveUp) { model.moveStop(stop, toDay: p.day, index: p.index - 1) }
        return true
    }

    @discardableResult
    func moveDown(_ stop: UUID) -> Bool {
        guard let p = position(of: stop), p.index < p.count - 1 else { return false }
        step(Words.moveDown) { model.moveStop(stop, toDay: p.day, index: p.index + 1) }
        return true
    }

    /// The stop goes to the end of another day of the trip: one step, although two days change.
    @discardableResult
    func move(_ stop: UUID, toDay day: Int) -> Bool {
        guard let p = position(of: stop), p.day != day, model.dayItems.contains(where: { $0.index == day }) else { return false }
        step(Words.moveToDay) { model.moveStop(stop, toDay: day, index: nil) }
        return true
    }

    /// A drop on the upper half of `target`: `stop` goes before it, in the target's day.
    @discardableResult
    func move(_ stop: UUID, before target: UUID) -> Bool { move(stop, onto: target, side: .before) }

    /// A drop: `stop` goes before or after `target` (the half of the card it landed on), in the target's day. One step named as the move reads (Move Up, Move Down, or Move to Day
    /// from one day to another); a drop that would change nothing is no step.
    @discardableResult
    func move(_ stop: UUID, onto target: UUID, side: DropSide) -> Bool {
        guard stop != target, let from = position(of: stop), let to = position(of: target), let index = Self.dropIndex(from: from, target: to, side: side) else { return false }
        let name = from.day != to.day ? Words.moveToDay : (index < from.index ? Words.moveUp : Words.moveDown)
        step(name) { model.moveStop(stop, toDay: to.day, index: index) }
        return true
    }

    /// Where the dragged stop is inserted in the target's day, counting that day without the stop (`BuildModel.moveStop`); nil when the drop changes nothing (onto itself, or
    /// to the place it already has).
    static func dropIndex(from: Position, target: Position, side: DropSide) -> Int? {
        if from.day == target.day, from.index == target.index { return nil }
        var index = target.index + (side == .after ? 1 : 0)
        if from.day == target.day, from.index < index { index -= 1 }
        if from.day == target.day, index == from.index { return nil }
        return index
    }

    @discardableResult
    func removeFromTrip(_ stop: UUID) -> Bool {
        guard position(of: stop) != nil else { return false }
        step(Words.remove) { model.removeStop(stop) }
        return true
    }

    /// ⌥⌘↑ and ⌥⌘↓ reorder the focused stop and Delete removes it (DESIGN 9).
    static func edit(forKey key: KeyEquivalent, modifiers: EventModifiers) -> StopEdit? {
        if modifiers == [.option, .command] {
            if key == .upArrow { return .moveUp }
            if key == .downArrow { return .moveDown }
        }
        if modifiers.isEmpty, key == .delete || key == .deleteForward { return .remove }
        return nil
    }

    /// One undo step named by the menu's own word: the move is the library's edit, wrapped in a group of its own that carries the name, so it is one step whether the window's
    /// manager groups by event or not, and whether the edit changes one day or two.
    fileprivate func step(_ name: String, _ body: () -> Void) {
        let manager = models.library.undoManager
        manager?.beginUndoGrouping()
        body()
        manager?.setActionName(name)
        manager?.endUndoGrouping()
    }
}

// MARK: - A stop's timing (G-A item 3)

/// What the Timing module reads of a stop, as plain values.
struct StopTiming: Equatable {
    var kind: StopKind
    var zone: TimeZone
    /// Every window the sun makes there that day, and the chosen one.
    var windows: [BuildWindowOption]
    var session: LightWindowKind
    var setUpMinutes: Int
    /// 0 is "until the window ends" for a light stop, "no set time" for a waypoint and "overnight" for a lodging.
    var dwellMinutes: Int
    var fixedArrival: LocalTime?
    /// The time the plan itself gives the stop (to the minute, in the stop's own zone): where "Arrive by" starts when the switch goes on.
    var planArrival: LocalTime?
    /// A light stop's window end, and for the other kinds when you are free to leave: the read-only line under Time at stop.
    var windowEnd: Date?
    var leaveAt: Date?
}

extension TripEditActions {
    /// The words of the Timing module (G-A item 3; the lead's ruling of 25 Dec): the title, the row labels in sentence case, and the undo steps' names, which are the library's own.
    enum TimingWords {
        static var title: String { String(localized: "Timing") }
        static var lightWindow: String { String(localized: "Light window") }
        static var setUpTime: String { String(localized: "Set-up time") }
        static var timeAtStop: String { String(localized: "Time at stop") }
        static var fixedArrival: String { String(localized: "Fixed arrival") }
        static var arriveBy: String { String(localized: "Arrive by") }
        static var untilWindowEnds: String { String(localized: "Until the window ends") }
        static var noSetTime: String { String(localized: "No set time") }
        static var overnight: String { String(localized: "Overnight") }
        static func windowEnds(at time: String) -> String { String(localized: "Window ends at \(time)") }
        static func leaveAt(_ time: String) -> String { String(localized: "Leave at \(time)") }
        static var changeLightWindow: String { "Change Light Window" }
        static var changeSetUpTime: String { "Change Set-Up Time" }
        static var changeTimeAtStop: String { "Change Time at Stop" }
        static var changeArrivalTime: String { "Change Arrival Time" }
    }

    /// The set-up stepper: 0 to 120 minutes in fives.
    static let setUpMinutes = 0...120
    static let setUpStep = 5
    /// The Time at stop menu's durations, in minutes: 15 min to 3 h.
    static let dwellMinutes = [15, 30, 45, 60, 90, 120, 180]

    private func stopValue(_ id: UUID) -> BuildStop? { model.stops.first { $0.id == id } }

    /// What the Timing module shows of a stop; nil for a stop that is not in the trip.
    func timing(for stop: UUID) -> StopTiming? {
        guard let s = stopValue(stop) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = s.timeZone
        let plan = (s.arriveAbout ?? s.time).map { date -> LocalTime in
            let parts = calendar.dateComponents([.hour, .minute], from: date)
            return LocalTime(hour: parts.hour ?? 0, minute: parts.minute ?? 0)
        }
        return StopTiming(kind: s.kind, zone: s.timeZone, windows: s.kind == .light ? s.options : [], session: s.session, setUpMinutes: s.setUpBufferMinutes, dwellMinutes: s.dwellMinutes,
                          fixedArrival: s.fixedArrival, planArrival: plan, windowEnd: s.kind == .light ? s.windowEnd : nil, leaveAt: s.kind == .light ? nil : s.shootUntil)
    }

    /// How long you stay: 0 is the stop's own default (the window's end, no set time, overnight). One step, "Change Time at Stop".
    @discardableResult
    func setDwell(_ stop: UUID, minutes: Int) -> Bool {
        guard let s = stopValue(stop), s.dwellMinutes != max(0, minutes) else { return false }
        step(TimingWords.changeTimeAtStop) { model.setDwell(stop, minutes: max(0, minutes)) }
        return true
    }

    /// Minutes of set-up before the window, a light stop's, kept to the stepper's range. One step, "Change Set-Up Time".
    @discardableResult
    func setSetUp(_ stop: UUID, minutes: Int) -> Bool {
        let clamped = min(max(minutes, Self.setUpMinutes.lowerBound), Self.setUpMinutes.upperBound)
        guard let s = stopValue(stop), s.kind == .light, s.setUpBufferMinutes != clamped else { return false }
        step(TimingWords.changeSetUpTime) { model.setBuffer(stop, minutes: clamped) }
        return true
    }

    /// Another of the day's windows at a light stop. One step, "Change Light Window".
    @discardableResult
    func setLightWindow(_ stop: UUID, to session: LightWindowKind) -> Bool {
        guard let s = stopValue(stop), s.kind == .light, s.session != session, s.options.contains(where: { $0.kind == session }) else { return false }
        step(TimingWords.changeLightWindow) { model.setSession(stop, to: session) }
        return true
    }

    /// A waypoint or lodging fixed to this time. One step, "Change Arrival Time".
    @discardableResult
    func setArrival(_ stop: UUID, to time: LocalTime) -> Bool {
        guard let s = stopValue(stop), s.kind != .light, s.fixedArrival != time else { return false }
        step(TimingWords.changeArrivalTime) { model.setFixedArrival(stop, to: time) }
        return true
    }

    /// The Fixed arrival switch on: the stop is fixed at the time the plan gives it now.
    @discardableResult
    func fixArrival(_ stop: UUID) -> Bool {
        guard let s = stopValue(stop), s.fixedArrival == nil, let plan = timing(for: stop)?.planArrival else { return false }
        return setArrival(s.id, to: plan)
    }

    /// The switch off: the plan times the stop again. One step, "Change Arrival Time".
    @discardableResult
    func freeArrival(_ stop: UUID) -> Bool {
        guard let s = stopValue(stop), s.kind != .light, s.fixedArrival != nil else { return false }
        step(TimingWords.changeArrivalTime) { model.setFixedArrival(stop, to: nil) }
        return true
    }
}

// MARK: - A place card's actions (G-A item 4)

/// What the place card's More menu offers and does, as values, so each is run without drawing. Share (the Apple Maps link, nothing stored), Edit Place (the place editor sheet,
/// for a place of the library), Copy Coordinates, and for a place the person made, Delete Place with a confirmation. Move Pin, Look Around and More from Apple Maps are cut
/// until phase 3 builds them: a menu item that does nothing is worse than none.
@MainActor struct PlaceActions {
    let models: PanelModels
    let placeID: UUID

    enum MoreItem: Equatable, Sendable { case share, editPlace, copyCoordinates, deletePlace }

    /// The words of the menu and of the Delete confirmation (the lead's rulings of 25 Dec).
    enum Words {
        static var share: String { String(localized: "Share") }
        static var editPlace: String { String(localized: "Edit Place") }
        static var copyCoordinates: String { String(localized: "Copy Coordinates") }
        static var deletePlace: String { String(localized: "Delete Place") }
        static func deleteTitle(_ name: String) -> String { String(localized: "Delete “\(name)”?") }
        /// "This also removes it from 1 trip.", "…3 trips."; nothing when no trip uses the place.
        static func deleteMessage(trips: Int, locale: Locale = .current) -> String? {
            trips > 0 ? String(localized: "This also removes it from \(InflectedCount.trips(trips, locale: locale)).", locale: locale) : nil
        }
    }

    /// The menu's items, in order: Share first, Delete Place last. Edit Place is for a place of the library (saved or the person's own), Delete Place for a place the person made
    /// (the place's origin is "Added by you"), so a catalogue or searched place has the rest and never a Delete.
    static func moreItems(canEdit: Bool, isOwn: Bool) -> [MoreItem] {
        [.share] + (canEdit ? [.editPlace] : []) + [.copyCoordinates] + (isOwn ? [.deletePlace] : [])
    }

    /// The place is one the person made ("Added by you"): the field that decides whether Delete Place is offered.
    var isOwnSpot: Bool { models.library.place(id: placeID)?.origin == .user }

    /// Whether the editor can be opened over the place: it is a saved or an own place of the library.
    var canEdit: Bool { models.library.placeEdit(id: placeID) != nil }

    /// The place editor, as a sheet over the panel.
    func editPlace() { models.navigator.openPlaceEditor(placeID) }

    /// How many trips have a stop at the place: what its deletion also takes the place out of.
    func tripsUsing() -> Int {
        models.library.trips.filter { row in models.library.trip(id: row.id)?.stops.contains { $0.place.id == placeID } == true }.count
    }

    /// Deletes a place the person made, with the stops that used it, as one undo step ("Delete Place") that brings them all back where they were. False, and nothing done, for any
    /// other place.
    @discardableResult
    func deleteOwnSpot() -> Bool {
        guard isOwnSpot else { return false }
        let manager = models.library.undoManager
        manager?.beginUndoGrouping()
        models.library.deletePlace(placeID)
        manager?.setActionName(Words.deletePlace)
        manager?.endUndoGrouping()
        return true
    }
}

// MARK: - The trip's More menu (G-A item 5)

/// What the trip's More menu does: Duplicate, Move to Folder and Delete with its confirmation. Rename, Change Dates and Set Start Place are Trip Settings' (G-B), and are not in the
/// menu where nothing answers them. Each is the library's own edit, one undo step named by the library ("Duplicate Trip", "Move Trips", "Delete Trip").
@MainActor struct TripMenuActions {
    let models: PanelModels
    let tripID: UUID

    enum Words {
        static var duplicate: String { String(localized: "Duplicate") }
        static var moveToFolder: String { String(localized: "Move to Folder") }
        static var delete: String { String(localized: "Delete") }
        static var noFolder: String { String(localized: "No Folder") }
        static var deleteTrip: String { String(localized: "Delete Trip") }
        static func deleteTitle(_ name: String) -> String { String(localized: "Delete “\(name)”?") }
        static var duplicateStep: String { "Duplicate Trip" }
        static var moveStep: String { "Move Trips" }
        static var deleteStep: String { "Delete Trip" }
    }

    private var library: LibraryModel { models.library }

    /// The folders a trip can be filed in, in the library's order.
    var folders: [FolderRow] { library.tripFolders }
    /// The folder the trip is in now; nil for unfiled.
    var currentFolder: UUID? { library.tripRow(id: tripID)?.folderID }
    var tripName: String { library.tripRow(id: tripID)?.name ?? "" }

    private func step(_ name: String, _ body: () -> Void) {
        let manager = library.undoManager
        manager?.beginUndoGrouping()
        body()
        manager?.setActionName(name)
        manager?.endUndoGrouping()
    }

    /// A copy of the trip, filed beside it: its id.
    @discardableResult
    func duplicate() -> UUID? {
        guard library.tripRow(id: tripID) != nil else { return nil }
        var copy: UUID?
        step(Words.duplicateStep) { copy = library.duplicateTrip(tripID) }
        return copy
    }

    /// Files the trip in `folder` (nil: unfiled). False when it is already there or the folder is not one of the library's.
    @discardableResult
    func move(toFolder folder: UUID?) -> Bool {
        guard library.tripRow(id: tripID) != nil, currentFolder != folder, folder.map({ id in folders.contains { $0.id == id } }) ?? true else { return false }
        step(Words.moveStep) { library.moveTrips([tripID], to: folder) }
        return true
    }

    /// The menu's Delete: the panel asks first.
    func requestDelete() { models.navigator.tripDeleteRequest = tripID }

    /// The confirmation's Delete Trip: the trip closes (the panel is Home, not a page for a trip that is gone), the trip goes with its stops, and the request is answered. One undo
    /// step, "Delete Trip", that brings the trip back whole. False for a trip that is not in the library.
    @discardableResult
    func delete() -> Bool {
        defer { if models.navigator.tripDeleteRequest == tripID { models.navigator.tripDeleteRequest = nil } }
        guard library.tripRow(id: tripID) != nil else { return false }
        if models.navigator.split.trip == tripID { models.navigator.closeTrip() }
        step(Words.deleteStep) { library.deleteTrip(tripID) }
        return true
    }

    /// The confirmation was cancelled: nothing is deleted.
    func cancelDelete() { if models.navigator.tripDeleteRequest == tripID { models.navigator.tripDeleteRequest = nil } }
}

/// The confirmation of the More menu's Delete, shown by the trip's own page: the one view every host of the trip draws (the panel's level, and the iPad's inspector root), so it is shown
/// once and by every host. "Delete “<name>”?" with Delete Trip (destructive) and Cancel, and no message.
struct TripDeleteConfirmation: ViewModifier {
    let models: PanelModels
    let tripID: UUID
    @Environment(\.locale) private var locale

    /// This trip's Delete was asked for.
    static func isAsked(request: UUID?, trip: UUID) -> Bool { request != nil && request == trip }

    private var navigator: AppNavigator { models.navigator }

    func body(content: Content) -> some View {
        let actions = TripMenuActions(models: models, tripID: tripID)
        content.confirmationDialog(TripMenuActions.Words.deleteTitle(actions.tripName),
                                   isPresented: Binding(get: { Self.isAsked(request: navigator.tripDeleteRequest, trip: tripID) }, set: { if !$0 { actions.cancelDelete() } }),
                                   titleVisibility: .visible) {
            Button(TripMenuActions.Words.deleteTrip, role: .destructive) { actions.delete() }
            Button(String(localized: "Cancel", locale: locale), role: .cancel) { actions.cancelDelete() }
        }
    }
}
