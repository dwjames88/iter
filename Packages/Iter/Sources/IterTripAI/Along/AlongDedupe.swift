import IterDiscovery
import IterModel

/// One place from several sources, and the places already in the trip .
public enum AlongDedupe {
    /// Two candidates are one place within this distance when their names match and either has no Place ID.
    public static let sameNameMeters = 300.0
    /// A candidate this close to a stop or the start place is already in the trip.
    public static let inTripMeters = 150.0

    /// One entry per place, the same whatever order the sources answered in. The candidates are first put in one fixed
    /// order: source order (his saved place, the catalogue, Apple, then each open source by id), then Place ID, then id. Each then
    /// joins the NEAREST group it may join, else starts its own:
    /// - a candidate with a Place ID joins only a group holding that Place ID, or a group holding no Place ID at all; a group never
    ///   holds two different Place IDs, so two different Place IDs are two places however close, even through a third result;
    /// - a group holding the same Place ID is joined however far; the same saved record joins too;
    /// - otherwise it may join when `DiscoveryNames.matches` holds for its name and one member's and they are within 300 m
    ///   (`Coordinate.distance`).
    /// "Nearest" is the smallest distance to any member; a tie goes to the group made first. A merged place keeps the union of kinds
    /// and sources, and the name, Place ID, saved record and coordinate of its first candidate in that fixed order, so every figure
    /// on its row is of one point (the facts are computed after the merge). The result is in the fixed order of each group's first.
    public static func merge(_ candidates: [AlongCandidate]) -> [AlongCandidate] {
        var groups: [[AlongCandidate]] = []
        for candidate in candidates.sorted(by: precedes) {
            var best: (index: Int, meters: Double)?
            for (index, group) in groups.enumerated() where canJoin(candidate, group) {
                let meters = group.map { $0.coordinate.distance(to: candidate.coordinate) }.min() ?? .infinity
                if best.map({ meters < $0.meters }) ?? true { best = (index, meters) }
            }
            if let best { groups[best.index].append(candidate) } else { groups.append([candidate]) }
        }
        return groups.map { group in
            let lead = group[0]
            return AlongCandidate(id: lead.id, name: lead.name, coordinate: lead.coordinate,
                                  placeID: lead.placeID ?? group.lazy.compactMap(\.placeID).first,
                                  savedPlaceID: lead.savedPlaceID ?? group.lazy.compactMap(\.savedPlaceID).first,
                                  kinds: group.flatMap(\.kinds), sources: group.flatMap(\.sources))
        }
    }

    /// The fixed order: first source, then Place ID (none first), then id. A total order, since ids are unique within a run.
    static func precedes(_ a: AlongCandidate, _ b: AlongCandidate) -> Bool {
        switch (a.sources.first, b.sources.first) {
        case let (x?, y?) where x != y: return x < y
        case (nil, _?): return false
        case (_?, nil): return true
        default: break
        }
        let (p, q) = (a.placeID ?? "", b.placeID ?? "")
        if p != q { return p < q }
        return a.id < b.id
    }

    /// Whether `candidate` may join `group` (see `merge`).
    static func canJoin(_ candidate: AlongCandidate, _ group: [AlongCandidate]) -> Bool {
        let ids = Set(group.compactMap(\.placeID))
        if let id = candidate.placeID {
            if ids.contains(id) { return true }
            if !ids.isEmpty { return false }
        }
        if let saved = candidate.savedPlaceID, group.contains(where: { $0.savedPlaceID == saved }) { return true }
        return group.contains { DiscoveryNames.matches(candidate.name, $0.name) && candidate.coordinate.distance(to: $0.coordinate) <= sameNameMeters }
    }

    /// The candidates not already in the trip, and how many were (the foot's "1 already in this trip"). A candidate is in the trip
    /// when its Place ID equals a stop's `place.externalID`, when it is his saved place that a stop already uses, or when it is
    /// within 150 m of a stop or of the start place.
    public static func excludingStops(_ candidates: [AlongCandidate], trip: Trip, start: Place?) -> (kept: [AlongCandidate], inTrip: Int) {
        let ids = Set(trip.stops.compactMap(\.place.externalID))
        let records = Set(trip.stops.map(\.place.id))
        let points = trip.stops.map(\.place.coordinate) + (start.map { [$0.coordinate] } ?? [])
        var kept: [AlongCandidate] = []
        var inTrip = 0
        for candidate in candidates {
            let byID = candidate.placeID.map(ids.contains) ?? false
            let byRecord = candidate.savedPlaceID.map(records.contains) ?? false
            let byDistance = points.contains { $0.distance(to: candidate.coordinate) <= inTripMeters }
            if byID || byRecord || byDistance { inTrip += 1 } else { kept.append(candidate) }
        }
        return (kept, inTrip)
    }
}
