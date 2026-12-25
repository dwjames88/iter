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

    /// A drop: `stop` goes before `target`, in the target's day (the index counts the day without the stop that moves).
    @discardableResult
    func move(_ stop: UUID, before target: UUID) -> Bool {
        guard stop != target, let from = position(of: stop), let to = position(of: target) else { return false }
        var index = to.index
        if from.day == to.day, from.index < to.index { index -= 1 }
        if from.day == to.day, index == from.index { return false }
        let name = from.day != to.day ? Words.moveToDay : (index < from.index ? Words.moveUp : Words.moveDown)
        step(name) { model.moveStop(stop, toDay: to.day, index: index) }
        return true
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
    private func step(_ name: String, _ body: () -> Void) {
        let manager = models.library.undoManager
        manager?.beginUndoGrouping()
        body()
        manager?.setActionName(name)
        manager?.endUndoGrouping()
    }
}
