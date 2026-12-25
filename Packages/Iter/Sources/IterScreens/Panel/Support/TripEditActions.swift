import SwiftUI
import IterFeatures
import IterModel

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
