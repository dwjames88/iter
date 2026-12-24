import Foundation
import IterGoActivity
import IterModel

/// The map's layers from the models (DESIGN.md 3.1, 3.2): what Find, the Library and the open trip hold, as the values the map draws.
/// One place, so the iPhone, the iPad and the Mac draw the same pins from the same models. It reads what the models hold at the call,
/// keeps nothing and moves no camera (the rules of 3.6 are `MapSession`'s).
///
/// `symbol` names a category's SF Symbol and `time` writes a window's start in the place's own zone and the reader's clock format; both
/// live in `IterUI`, which this target does not import, so the shell passes them.
@MainActor
public enum ModelLayers {
    /// Results, saved places, the open trip and the searched area, in one value. A saved place that is a result, or a stop of the open
    /// trip, is drawn once, as that. `trip` is the open trip's model, or nil when no trip is open.
    ///
    /// While Go runs (`go` is the Go tray's snapshot) the map draws only Go's own content (`go(_:)`): you, the leg to the next stop and
    /// that stop. Nothing else competes with it.
    public static func layers(find: FindModel, library: LibraryModel, trip: BuildModel?, go: GoSnapshot? = nil,
                              symbol: (PlaceCategory) -> String, time: (Date, TimeZone) -> String) -> MapLayers {
        if let go, let running = Self.go(go) { return running }
        let trip = trip.flatMap(Self.trip(of:))
        let results = stopPlaces(in: results(find: find, time: time), of: trip)
        let drawn = Set(results.map(\.placeID)).union(trip?.stops.compactMap(\.placeID) ?? [])
        return MapLayers(results: results, saved: saved(library: library, excluding: drawn, symbol: symbol), trip: trip,
                         areaOutline: find.mapContent.outline)
    }

    /// One pin per result row, ranked as the list is. The pin's place is the one the row's card opens: your saved place of that name,
    /// else the place the row made for itself.
    public static func results(find: FindModel, time: (Date, TimeZone) -> String) -> [ResultPin] {
        find.rows.enumerated().compactMap { index, row in
            guard let place = find.savedPlace(matching: row.name, at: row.coordinate) ?? find.places[row.id] else { return nil }
            return ResultPin(placeID: place.id, coordinate: row.coordinate, name: row.name, rank: index + 1, score: row.score?.value,
                             window: row.score?.kind, timeText: row.score.map { time($0.start, $0.timeZone) },
                             isLowConfidence: row.score?.isLowConfidence ?? false, isSaved: row.isSaved)
        }
    }

    /// A result that is the same place as a stop of the open trip draws only as that stop (DESIGN.md 3.2, R10-8). The flattener drops a
    /// result whose place is a stop's, but a result carries the place its card opens (yours of that name, else the catalogue's), which
    /// is not the stop's when the stop is a place that is not saved: the result then drew on top of its own stop (REVIEW-5, R5-S5). So
    /// the result takes the stop's place, matched as a result is matched to a saved place (`FindModel.savedPlace(matching:at:)`): the
    /// same folded name AND within `FindModel.samePlaceRadiusMeters`, the nearest stop when several qualify. A stop with no place
    /// behind it matches nothing. Nothing else about the result changes: its rank, score and coordinate stay, so the results framing
    /// is the one it was.
    static func stopPlaces(in results: [ResultPin], of trip: TripLayer?) -> [ResultPin] {
        guard let trip, !results.isEmpty else { return results }
        let stops = trip.stops.compactMap { stop in
            stop.placeID.map { (place: $0, name: FindModel.comparableName(stop.name), coordinate: stop.coordinate) }
        }.filter { !$0.name.isEmpty }
        guard !stops.isEmpty else { return results }
        return results.map { result in
            let wanted = FindModel.comparableName(result.name)
            guard !wanted.isEmpty, !stops.contains(where: { $0.place == result.placeID }) else { return result }
            var best: (place: UUID, metres: Double)?
            for stop in stops where stop.name == wanted {
                let metres = stop.coordinate.distance(to: result.coordinate)
                guard metres <= FindModel.samePlaceRadiusMeters, best == nil || metres < best!.metres else { continue }
                best = (stop.place, metres)
            }
            guard let best else { return result }
            var matched = result
            matched.placeID = best.place
            return matched
        }
    }

    /// Go, while a trip runs (DESIGN.md 7.1, wireframes 07 and 08): where you are, the leg from there to the next stop, and the next stop
    /// as a stop pin on its own (the shell selects it). Nil when nothing runs (idle or finished) or there is no next stop. With no road
    /// path in the snapshot the leg is the straight line between the two; the Go model's own road path replaces it in phase 2.
    public static func go(_ snapshot: GoSnapshot) -> MapLayers? {
        guard snapshot.phase != .idle, snapshot.phase != .finished, let next = snapshot.next, let tripID = snapshot.tripID else { return nil }
        let stop = StopPin(tripID: tripID, stopID: next.id, coordinate: next.coordinate, name: next.name, number: next.number,
                           role: next.kind == .lodging ? .lodging : .stop, day: next.dayIndex)
        let leg = snapshot.here.map { [$0, next.coordinate] } ?? []
        return MapLayers(trip: TripLayer(tripID: tripID, activeDay: next.dayIndex, stops: [stop]),
                         go: GoLayer(remainingPath: leg, you: snapshot.here, nextStop: next.coordinate))
    }

    /// Your saved places and own spots, except those in `excluding`.
    public static func saved(library: LibraryModel, excluding: Set<UUID> = [], symbol: (PlaceCategory) -> String) -> [SavedPin] {
        library.savedPlaces.filter { !excluding.contains($0.id) }.map {
            SavedPin(placeID: $0.id, coordinate: $0.coordinate, name: $0.name, symbolName: symbol($0.category), isOwnSpot: $0.origin == .user)
        }
    }

    /// The open trip: its start place (number 0) and its stops numbered across the whole trip, as the timeline numbers them, and each
    /// leg's stored road path. Nil until the model has planned the trip.
    public static func trip(of build: BuildModel) -> TripLayer? {
        let map = build.mapContent
        guard !map.waypoints.isEmpty else { return nil }
        let places = Dictionary(uniqueKeysWithValues: build.rows.compactMap { row -> (UUID, UUID)? in
            if case .stop(let stop) = row.kind { (stop.id, stop.placeID) } else { nil }
        })
        let durations = Dictionary(uniqueKeysWithValues: build.rows.compactMap { row -> (UUID, String)? in
            row.drive.flatMap { drive in drive.seconds.map { (drive.toStopID, BuildText.duration($0, locale: .current)) } }
        })
        var stops = map.waypoints.map {
            StopPin(tripID: build.tripID, stopID: $0.stopID, placeID: places[$0.stopID], coordinate: $0.coordinate, name: $0.name,
                    number: $0.number, role: $0.kind == .lodging ? .lodging : .stop, day: $0.day)
        }
        if let start = build.startPlace {
            stops.insert(StopPin(tripID: build.tripID, stopID: start.placeID, placeID: start.placeID, coordinate: start.coordinate,
                                 name: start.name, number: 0, role: .start, day: 0), at: 0)
        }
        let legs = map.legs.map {
            LegValue(id: $0.toStopID.uuidString, day: $0.day, path: $0.path, isEstimated: $0.isEstimate,
                     durationText: durations[$0.toStopID] ?? "", fromStopID: $0.fromStopID, toStopID: $0.toStopID)
        }
        return TripLayer(tripID: build.tripID, activeDay: build.selectedDay, stops: stops, legs: legs)
    }
}
