import Foundation

/// How the panel's path divides where a trip has a column of its own (DESIGN.md 1.3, 1.4, R11). It divides by kind, not by position: the
/// sidebar's stack holds Suggestions, Results, place cards and the lists; the inspector's holds the trip, which is its root page, and its
/// stops. A search made while a trip is open is the sidebar's, and each stack pops its own levels. Where the sidebar is hidden and a card
/// cannot float (`AppNavigator.cardsInInspector`) the place cards go in the inspector's stack instead of the hidden sidebar's. The phone does
/// not split: its one stack takes the whole path.
///
/// The path keeps the order levels were opened in, which the navigator's own moves read (`top`). A part is written back by removing the
/// levels it dropped and appending the ones it added, so the other stack is never reordered or touched.
public struct PanelPathSplit: Equatable, Sendable {
    /// The whole path.
    public private(set) var path: [PanelRoute]
    private let cardsInInspector: Bool

    public init(_ path: [PanelRoute], cardsInInspector: Bool = false) {
        self.path = path
        self.cardsInInspector = cardsInInspector
    }

    private var tripIndex: Int? { path.firstIndex { if case .trip = $0 { true } else { false } } }

    /// The open trip: the first trip on the path.
    public var trip: UUID? { if let tripIndex, case .trip(let id) = path[tripIndex] { id } else { nil } }

    private func isTripLevel(_ route: PanelRoute) -> Bool {
        switch route {
        case .trip, .stop, .tripVehicle, .tripSummary, .addStop: true
        default: false
        }
    }

    /// The levels of the inspector's stack, trip and stops, and the cards it holds while the sidebar is hidden.
    private func isInspector(_ route: PanelRoute) -> Bool {
        if isTripLevel(route) { return true }
        if case .place = route { return cardsInInspector && tripIndex != nil }
        return false
    }

    /// The positions in `path` of one stack's levels, bottom first. The trip is the inspector's root, not one of its levels.
    private func slots(inspector: Bool) -> [Int] { path.indices.filter { isInspector(path[$0]) == inspector && $0 != tripIndex } }

    /// The sidebar's stack: every level that is not the trip's.
    public var sidebar: [PanelRoute] {
        get { slots(inspector: false).map { path[$0] } }
        set { replace(inspector: false, with: newValue) }
    }

    /// The inspector's stack: the levels over the trip.
    public var inspector: [PanelRoute] {
        get { slots(inspector: true).map { path[$0] } }
        set { replace(inspector: true, with: newValue) }
    }

    private mutating func replace(inspector: Bool, with new: [PanelRoute]) {
        let slots = slots(inspector: inspector)
        let kept = zip(slots, new).prefix { path[$0] == $1 }.count
        for slot in slots.dropFirst(kept).reversed() { path.remove(at: slot) }
        path += new.dropFirst(kept)
    }

    /// Closing the inspector: the trip and its stops go, and the sidebar's levels stay.
    public mutating func closeTrip() { path.removeAll(where: isTripLevel) }

    /// Back from `level`: it and what is pushed over it in its own stack. Nothing in the other stack moves. Back from the trip closes it.
    public mutating func pop(from level: PanelRoute) {
        if let trip, level == .trip(trip) { return closeTrip() }
        let inInspector = isInspector(level)
        let part = inInspector ? inspector : sidebar
        guard let index = part.lastIndex(of: level) else { return }
        if inInspector { inspector = Array(part[..<index]) } else { sidebar = Array(part[..<index]) }
    }
}

extension AppNavigator {
    /// The path as the wide layouts draw it.
    public var split: PanelPathSplit { PanelPathSplit(path, cardsInInspector: cardsInInspector) }
}
