import Foundation
import IterModel
import IterSources
import IterDiscovery

// The order of the Results rows (DESIGN.md 2.3, "Sort"): Best Light, Nearest, Shortest Drive, and when each is applied.
//
// The rule that matters: rows never shuffle one by one as scores or routes trickle in. The engine's order is shown until the values the
// sort needs have all resolved (or failed) or a short bounded wait has passed; then the order is set in ONE step (`sortPhase` becomes
// `.sorted`). After that a row that arrives is placed by the sort among the rows already there without moving any of them, and a
// score that changes moves nothing (`isOrderStale` says the order is no longer what the sort would give; `sortNow()` sets it again).
// The user changing the sort, the window or the day is a new cycle: rows stay where they are until the new values have resolved.

/// How two rows compare under a sort. Built once per ordering from the rows being ordered, so the comparison is one consistent rule.
struct RowSorter {
    let sort: FindSort
    /// Every row being ordered has a routed drive, so a tie can be broken by the router's time; otherwise by straight-line distance, for
    /// every row alike (never one rule for some pairs and another for others).
    let allRouted: Bool

    init(sort: FindSort, rows: [FindRow]) {
        self.sort = sort
        allRouted = !rows.isEmpty && rows.allSatisfy { $0.drive?.seconds != nil }
    }

    func precedes(_ a: FindRow, _ b: FindRow) -> Bool {
        switch sort {
        case .bestLight:
            // Higher score first; a row with no score is after every row with one.
            if a.score?.value != b.score?.value {
                guard let x = a.score?.value else { return false }
                guard let y = b.score?.value else { return true }
                return x > y
            }
            return driveThenName(a, b)
        case .nearest:
            if a.distanceKm != b.distanceKm { return Self.ascending(a.distanceKm, b.distanceKm) }
            return Self.name(a, b)
        case .shortestDrive:
            if a.drive?.seconds != b.drive?.seconds { return Self.ascending(a.drive?.seconds, b.drive?.seconds) }
            if a.distanceKm != b.distanceKm { return Self.ascending(a.distanceKm, b.distanceKm) }
            return Self.name(a, b)
        }
    }

    private func driveThenName(_ a: FindRow, _ b: FindRow) -> Bool {
        if allRouted {
            if a.drive?.seconds != b.drive?.seconds { return Self.ascending(a.drive?.seconds, b.drive?.seconds) }
        } else if a.distanceKm != b.distanceKm {
            return Self.ascending(a.distanceKm, b.distanceKm)
        }
        return Self.name(a, b)
    }

    /// `x` before `y` when it is smaller; a missing value is after every value.
    private static func ascending<T: Comparable>(_ x: T?, _ y: T?) -> Bool {
        guard let x else { return false }
        guard let y else { return true }
        return x < y
    }

    private static func name(_ a: FindRow, _ b: FindRow) -> Bool {
        switch a.name.localizedStandardCompare(b.name) {
        case .orderedAscending: return true
        case .orderedDescending: return false
        case .orderedSame: return a.id < b.id
        }
    }
}

extension FindModel {
    // MARK: What is shown

    /// The places in display order. Without a `sort`, the engine's order. With one: while unsettled, the order they were first shown in
    /// (new places append, in the engine's order); once `.sorted`, a place that arrives later is inserted by the sort without moving any
    /// place already there.
    func displayedPlaces() -> [DiscoveredPlace] {
        guard let sort else { return orderedPlaces() }
        let engine = orderedPlaces()
        let byID = Dictionary(engine.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        orderIDs.removeAll { byID[$0] == nil }
        let known = Set(orderIDs)
        let fresh = engine.filter { !known.contains($0.id) }
        if !fresh.isEmpty {
            if sortPhase == .sorted {
                var rowByID = Dictionary(engine.map { ($0.id, makeRow($0)) }, uniquingKeysWith: { a, _ in a })
                let sorter = RowSorter(sort: sort, rows: Array(rowByID.values))
                for d in fresh {
                    guard let row = rowByID[d.id] else { continue }
                    // Above the first row it outranks; the rows already there keep their order.
                    let at = orderIDs.firstIndex { id in rowByID[id].map { sorter.precedes(row, $0) } ?? false } ?? orderIDs.count
                    orderIDs.insert(d.id, at: at)
                }
                rowByID = [:]
            } else {
                orderIDs += fresh.map(\.id)
            }
        }
        return orderIDs.compactMap { byID[$0] }
    }

    /// Every found place's ids in the order the sort gives now.
    private func sortedIDs(for sort: FindSort) -> [String] {
        let rows = raw.map(makeRow)
        let sorter = RowSorter(sort: sort, rows: rows)
        return rows.sorted(by: sorter.precedes).map(\.id)
    }

    // MARK: When the order is set

    /// What the sort needs has resolved: a score (or its failure) for every row, or a route (or its failure) for every row; Nearest
    /// needs nothing the router or the store gives.
    func isSortResolved(_ sort: FindSort) -> Bool {
        switch sort {
        case .nearest:
            return true
        case .bestLight:
            guard scoreSource != nil else { return true }
            return raw.allSatisfy { d in scoreValues[d.id].map { $0.state != .loading } ?? false }
        case .shortestDrive:
            guard location.current != nil else { return true }
            return fetchingDrive.isEmpty && raw.allSatisfy { driveRoutes[$0.id] != nil || driveFailed.contains($0.id) }
        }
    }

    /// Rows exist and the search is running or over: something to order.
    var hasRowsToOrder: Bool { !raw.isEmpty && (phase == .discovering || phase == .finished) }

    /// A new cycle: the first rows arrived, the sort, the window or the day changed, or a search ended. Rows stay where they are. If
    /// everything the sort needs is already in, the order is set now; otherwise when it arrives, or when `sortSettleWait` has passed,
    /// whichever is first. Rows that arrive after the order is set are placed by the sort (`displayedPlaces`).
    func beginSettleCycle() {
        guard let sort else { return }
        settleTask?.cancel()
        settleTask = nil
        settleGeneration += 1
        sortPhase = .ordering
        guard hasRowsToOrder else { return }
        if sort == .shortestDrive, fetchingDrive.isEmpty { startDriveTimes() }
        if trySettle() { return }
        let mine = settleGeneration
        let wait = sortSettleWait
        let delay = sortSettleDelay
        settleTask = Task { [weak self] in
            await delay(wait)
            guard !Task.isCancelled, let self, self.settleGeneration == mine else { return }
            self.settle()
        }
    }

    /// Sets the order now if the search is over and the sort has what it needs for every row. While a search is still running the order
    /// is set only by the bounded wait: rows that are still arriving would be placed last, with no score, and moved again.
    @discardableResult
    func trySettle() -> Bool {
        guard let sort, sortPhase == .ordering, phase == .finished, !raw.isEmpty, isSortResolved(sort) else { return false }
        settle()
        return true
    }

    /// Sets the order in one step by the current sort, with whatever has resolved.
    func settle() {
        guard let sort else { return }
        settleTask?.cancel()
        settleTask = nil
        guard hasRowsToOrder else { return }
        orderIDs = sortedIDs(for: sort)
        sortPhase = .sorted
        rebuildRows()
    }

    /// A score or a route arrived: if the order is waiting for it, this may be the last one.
    func scoresChanged() {
        if sortPhase == .ordering { trySettle() } else { refreshOrderStale() }
    }

    func routesChanged() { scoresChanged() }

    /// "Sort Now": set the order by the current sort at once, with what is known (the link under the header, DESIGN.md 2.3).
    public func sortNow() {
        guard sort != nil else { return }
        settle()
    }

    func sortChanged() {
        if sort == nil {
            settleTask?.cancel()
            settleTask = nil
            settleGeneration += 1
            sortPhase = .ordering
            isOrderStale = false
            orderIDs = []
            rebuildRows()
            return
        }
        // Switching to a sort for the first time needs scores for every row.
        rebuildRows()
        beginSettleCycle()
    }

    func refreshOrderStale() {
        guard let sort, sortPhase == .sorted else {
            if isOrderStale { isOrderStale = false }
            return
        }
        let stale = sortedIDs(for: sort) != orderIDs
        if stale != isOrderStale { isOrderStale = stale }
    }

    // MARK: A real zone arrived

    /// A reverse lookup stated the zone of a selected place: it replaces the guess on the row, and a score asked for in the old zone is
    /// asked for again in the new one.
    func zoneLookedUp(rowID: String, placeID: UUID, zone: String) {
        guard TimeZone(identifier: zone) != nil else { return }
        let previous = rowZones[rowID]
        rowZones[rowID] = PlaceZone(identifier: zone, basis: .lookup)
        if previous?.identifier != zone, let target = scoreTargets[rowID], let source = scoreSource {
            source.cancel(target.place.id, day: target.day)
            scoreTargets[rowID] = nil
            scoreValues[rowID] = nil
            refreshScoreRequests()
        }
        refreshRow(rowID)
    }
}
