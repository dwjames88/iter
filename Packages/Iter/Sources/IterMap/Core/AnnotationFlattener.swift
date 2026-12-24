import Foundation
import IterFeatures
import IterModel

/// Turns the layers and the selection into annotation specs: the one place the rules of DESIGN.md 3.2 and 3.3 about which pin is
/// drawn, and how it clusters, are written down.
///
/// - A place that is a stop of the open trip draws only as the stop; a saved place that is also a result draws as the result pin
///   with the bookmark badge.
/// - Results cluster as `"result"` and saved places and own spots as `"saved"`, so a result cluster can never hide a saved
///   place (O14). Stops cluster as `"stop"` (the active day) and `"stop-dim"` (other days).
/// - The selected annotation leaves clustering, is `.required`, and goes to the front, for as long as it is selected.
struct AnnotationFlattener {
    var layers: MapLayers
    var selection: MapSelection?
    /// The camera as it last settled; only the light-direction labels, which sit where their lines end, depend on it.
    var visibleRegion: GeoRegion?
    /// Own spots are draggable on Mac.
    var ownSpotsAreDraggable: Bool = {
        #if os(macOS)
        true
        #else
        false
        #endif
    }()

    /// The ten best-ranked results are `.defaultHigh`; the rest `.defaultLow` (3.2).
    static let highPriorityRankLimit = 10
    /// The light lines hide beyond this visible span, and the labels with them (3.4).
    static let lightDirectionMaximumSpanMeters = 300_000.0
    /// A light line runs for this fraction of the visible map's shorter side (3.4).
    static let lightLineFraction = 0.42

    func specs() -> [AnnotationSpec] {
        var out: [AnnotationSpec] = []
        out.reserveCapacity(layers.results.count + layers.saved.count + (layers.trip?.stops.count ?? 0) + 8)
        let trip = layers.trip
        let stopPlaces = Set(trip?.stops.compactMap(\.placeID) ?? [])
        let resultPlaces = Set(layers.results.map(\.placeID))
        let savedPlaces = Set(layers.saved.map(\.placeID))
        let tripIsOpen = trip != nil
        let light = layers.lightDirection != nil

        // The place the selected day leaves from (the lodge, on the day after it) is drawn as that day's: the day starts there and its first
        // drive is a line on the map, which must not start at nothing (DESIGN 3.3 point 7, as ruled 24 Dec: P2).
        var departures: Set<UUID> = []
        if let trip, let day = trip.activeDay {
            for leg in trip.legs where leg.day == day {
                if let from = trip.endStops(of: leg)?.from, from.day != day { departures.insert(from.stopID) }
            }
        }
        for stop in trip?.stops ?? [] {
            let otherDay = trip?.activeDay.map { $0 != stop.day && !departures.contains(stop.stopID) } ?? false
            let selected = isSelected(stop)
            out.append(AnnotationSpec(
                id: "stop:\(stop.stopID.uuidString)", coordinate: stop.coordinate,
                content: PinContent(kind: .stop(number: stop.number, role: stop.role, otherDay: otherDay), isSelected: selected,
                                    name: selected ? stop.name : nil, nameAbove: selected && light),
                title: stop.accessibilityTitle, selection: stop.selection,
                clusterFamily: selected ? nil : (otherDay ? "stop-dim" : "stop"),
                priority: selected || !otherDay ? .required : .high, raisesToFront: selected, isDraggable: false))
        }

        for result in layers.results where !stopPlaces.contains(result.placeID) {
            let selected = selection == .place(result.placeID)
            let r = PinContent.Result(score: result.score, window: result.window, timeText: selected ? result.timeText : nil,
                                      lowConfidence: result.isLowConfidence, saved: result.isSaved || savedPlaces.contains(result.placeID))
            out.append(AnnotationSpec(
                id: "result:\(result.placeID.uuidString)", coordinate: result.coordinate,
                content: PinContent(kind: .result(r), isSelected: selected, name: selected ? result.name : nil, nameAbove: selected && light),
                title: result.accessibilityTitle, selection: .place(result.placeID),
                clusterFamily: selected ? nil : "result",
                priority: selected ? .required : (result.rank <= Self.highPriorityRankLimit ? .high : .low),
                raisesToFront: selected, isDraggable: false))
        }

        for saved in layers.saved where !stopPlaces.contains(saved.placeID) && !resultPlaces.contains(saved.placeID) {
            let selected = selection == .place(saved.placeID)
            out.append(AnnotationSpec(
                id: "saved:\(saved.placeID.uuidString)", coordinate: saved.coordinate,
                content: PinContent(kind: .saved(symbol: saved.symbolName, ownSpot: saved.isOwnSpot), isSelected: selected,
                                    name: selected ? saved.name : nil, nameAbove: selected && light),
                title: saved.accessibilityTitle, selection: .place(saved.placeID),
                clusterFamily: selected ? nil : "saved",
                priority: selected || !tripIsOpen ? .required : .high, raisesToFront: selected,
                isDraggable: saved.isOwnSpot && ownSpotsAreDraggable))
        }

        if let dropped = layers.droppedPin {
            out.append(AnnotationSpec(
                id: "dropped", coordinate: dropped.coordinate,
                content: PinContent(kind: .dropped, isSelected: true, name: dropped.title, nameAbove: light),
                title: dropped.title, selection: .dropped, clusterFamily: nil, priority: .required, raisesToFront: true,
                isDraggable: false))
        }

        if let trip {
            out.append(contentsOf: legAnnotations(trip))
        }
        out.append(contentsOf: lightLabels())
        return out
    }

    /// Whether a spec is the one the selection names, for the host to ignore MapKit's echo of a selection it just made. A place that
    /// is a stop of the open trip is selected as `.place(id)` or as `.stop`.
    func isSelected(_ stop: StopPin) -> Bool {
        switch selection {
        case .stop(let tripID, let stopID)?: tripID == stop.tripID && stopID == stop.stopID
        case .place(let id)?: stop.placeID == id
        default: false
        }
    }

    /// The annotation id the selection draws as.
    func selectedAnnotationID() -> String? {
        guard let selection else { return nil }
        let trip = layers.trip
        switch selection {
        case .stop(_, let stopID): return trip?.stops.contains { $0.stopID == stopID } == true ? "stop:\(stopID.uuidString)" : nil
        case .place(let id):
            if let stop = trip?.stops.first(where: { $0.placeID == id }) { return "stop:\(stop.stopID.uuidString)" }
            if layers.results.contains(where: { $0.placeID == id }) { return "result:\(id.uuidString)" }
            if layers.saved.contains(where: { $0.placeID == id }) { return "saved:\(id.uuidString)" }
            return nil
        case .dropped: return layers.droppedPin == nil ? nil : "dropped"
        case .appleFeature: return nil
        }
    }

    // MARK: Decorations

    /// A label on the selected leg and on every leg of the active day that is Tight or does not fit; a direction mark at the middle
    /// of each leg of the active day.
    private func legAnnotations(_ trip: TripLayer) -> [AnnotationSpec] {
        var out: [AnnotationSpec] = []
        for leg in trip.legs {
            let inActiveDay = trip.activeDay.map { $0 == leg.day } ?? true
            let isSelectedLeg = trip.selectedLegID == leg.id
            guard inActiveDay || isSelectedLeg, let mid = PathGeometry.midpoint(of: leg.path) else { continue }
            let ends = trip.endStops(of: leg).map { [$0.from.stopID, $0.to.stopID] }
            if isSelectedLeg || (inActiveDay && leg.flag != nil) {
                out.append(AnnotationSpec(
                    id: "leg-label:\(leg.id)", coordinate: mid.coordinate,
                    content: PinContent(kind: .legLabel(text: leg.durationText, flag: leg.flag, flagText: leg.flagText)),
                    title: [leg.durationText, leg.flagText].compactMap { $0 }.joined(separator: ", "), selection: nil,
                    clusterFamily: nil, priority: .required, raisesToFront: false, isDraggable: false, slidesAlong: leg.path, legStops: ends))
            }
            if inActiveDay {
                let bucket = Int((mid.bearing / 5).rounded()) * 5 % 360
                out.append(AnnotationSpec(
                    id: "leg-direction:\(leg.id)", coordinate: mid.coordinate,
                    content: PinContent(kind: .legDirection(bearing: bucket)), title: "", selection: nil,
                    clusterFamily: nil, priority: .high, raisesToFront: false, isDraggable: false, legStops: ends))
            }
        }
        return out
    }

    /// The label at the end of each light line: `0.42` of the visible map's shorter side from the place, along the bearing. None while
    /// the map is wider than 300 km, or before the camera has settled.
    private func lightLabels() -> [AnnotationSpec] {
        guard let light = layers.lightDirection, let region = visibleRegion else { return [] }
        let span = region.spanMeters
        guard span <= Self.lightDirectionMaximumSpanMeters else { return [] }
        let metersPerDegree = Coordinate.earthRadiusMeters * .pi / 180
        let shorter = min(region.latitudeDelta * metersPerDegree, region.longitudeDelta * metersPerDegree * cos(region.center.latitude * .pi / 180))
        let length = shorter * Self.lightLineFraction
        return light.lines.map { line in
            AnnotationSpec(
                id: "light-label:\(line.kind.rawValue)",
                coordinate: PathGeometry.destination(from: light.origin, bearing: line.bearing, meters: length),
                content: PinContent(kind: .lightLabel(text: line.labelText, window: line.window)), title: line.labelText, selection: nil,
                clusterFamily: nil, priority: .high, raisesToFront: false, isDraggable: false)
        }
    }
}
