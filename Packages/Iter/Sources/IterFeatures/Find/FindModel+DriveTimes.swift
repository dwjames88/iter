import Foundation
import IterModel
import IterSources

// Real drive times for the top results. Discovered places have no facing and the engine only knows straight-line distance,
// so after a run finishes the router (`RoutingProvider.route`, departing now) is asked for the top few visible results, one or
// two at a time. Each row says "straight-line" until its answer arrives, then "drive". A new run or a cancel stops it.
//
// One request per row, and it is the whole `Route`: the drive time, the road distance and the traffic and estimate flags all come
// from that one answer (DESIGN.md E18), never one from `eta` and the other from a second call.

/// Asks a router for routes with a bounded number in flight, and drops what a later `cancel()` or `fetch` superseded. `FindModel`
/// (result rows) and `LibraryModel` (Home rows) both queue their routes here, so the same width applies to both.
@MainActor
final class RouteQueue {
    private let routing: any RoutingProvider
    private let width: Int
    private var generation = 0
    private var task: Task<Void, Never>?

    init(routing: any RoutingProvider, width: Int) {
        self.routing = routing
        self.width = max(1, width)
    }

    /// Stops what is running; answers still on their way are dropped.
    func cancel() {
        generation += 1
        task?.cancel()
        task = nil
    }

    /// Replaces any batch in flight with this one. `onResult` runs on the main actor once per target, with the route or nil when the
    /// router could not answer; it is never called after `cancel()` or a newer `fetch`.
    func fetch(_ targets: [(id: String, destination: Coordinate)], from origin: Coordinate, departing: Date,
               onResult: @escaping @MainActor (String, Route?) -> Void) {
        cancel()
        guard !targets.isEmpty else { return }
        let mine = generation
        let routing = self.routing
        let width = self.width
        task = Task { [weak self] in
            await withTaskGroup(of: (String, Route?).self) { group in
                var next = 0
                func launch() {
                    guard next < targets.count else { return }
                    let (id, destination) = targets[next]
                    next += 1
                    group.addTask {
                        guard !Task.isCancelled else { return (id, nil) }
                        let route = try? await routing.route(from: origin, to: destination, departing: departing)
                        return (id, route)
                    }
                }
                for _ in 0..<min(width, targets.count) { launch() }
                for await (id, route) in group {
                    guard let self, self.generation == mine, !Task.isCancelled else { group.cancelAll(); return }
                    onResult(id, route)
                    launch()
                }
            }
        }
    }
}

extension FindModel {
    func cancelDriveTimes() {
        routeQueue.cancel()
        if !fetchingDrive.isEmpty {
            let ids = fetchingDrive
            fetchingDrive = []
            for id in ids { refreshRow(id) }
        }
    }

    /// Asks for the drive time of up to `driveTimeCount` visible results that have none yet (the selected result first). Under
    /// Shortest Drive every row is asked for, since the order needs all of them.
    func startDriveTimes() {
        routeQueue.cancel()
        guard let origin = location.current, configuration.driveTimeCount > 0 else { return }
        let count = sort == .shortestDrive ? rows.count : configuration.driveTimeCount
        var ids = rows.prefix(count).map(\.id)
        if let selectedID, rows.contains(where: { $0.id == selectedID }), !ids.contains(selectedID) { ids.insert(selectedID, at: 0) }
        let targets: [(id: String, destination: Coordinate)] = ids.compactMap { id in
            guard driveRoutes[id] == nil, !driveFailed.contains(id), let row = rows.first(where: { $0.id == id }) else { return nil }
            return (id, row.coordinate)
        }
        guard !targets.isEmpty else { return }
        for target in targets { fetchingDrive.insert(target.id) }
        for target in targets { refreshRow(target.id) }
        routeQueue.fetch(targets, from: origin, departing: now()) { [weak self] id, route in
            guard let self else { return }
            self.fetchingDrive.remove(id)
            if let route, route.seconds > 0 { self.driveRoutes[id] = route } else { self.driveFailed.insert(id) }
            self.refreshRow(id)
            self.refreshCardDrive(id)
            self.routesChanged()
        }
    }
}
