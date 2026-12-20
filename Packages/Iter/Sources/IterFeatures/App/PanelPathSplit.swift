import Foundation

/// How the panel's path divides where a trip has a column of its own (DESIGN.md 1.3, 1.4): the sidebar's stack takes every level before
/// the trip, the trip is the inspector's root page, and a stop's card is pushed in the inspector's own stack. The phone does not split:
/// its one stack takes the whole path. The parts join back into `AppNavigator.path`, so a push or a pop in either stack is one path.
public struct PanelPathSplit: Equatable, Sendable {
    /// The levels before the trip, or the whole path when no trip is open.
    public var sidebar: [PanelRoute]
    /// The open trip, if the path holds one.
    public var trip: UUID?
    /// The levels over the trip: the inspector's stack.
    public var inspector: [PanelRoute]

    public init(_ path: [PanelRoute]) {
        guard let index = path.firstIndex(where: { if case .trip = $0 { true } else { false } }), case .trip(let id) = path[index] else {
            (sidebar, trip, inspector) = (path, nil, [])
            return
        }
        (sidebar, trip, inspector) = (Array(path[..<index]), id, Array(path[(index + 1)...]))
    }

    public init(sidebar: [PanelRoute], trip: UUID?, inspector: [PanelRoute]) {
        (self.sidebar, self.trip, self.inspector) = (sidebar, trip, inspector)
    }

    /// The path these parts make. Levels over a trip that is not open do not exist.
    public var path: [PanelRoute] { sidebar + (trip.map { [PanelRoute.trip($0)] + inspector } ?? []) }
}

extension AppNavigator {
    /// The path as the wide layouts draw it.
    public var split: PanelPathSplit { PanelPathSplit(path) }
}
