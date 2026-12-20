import Foundation
import IterModel

// The values the map draws, by layer. Everything here is plain data (no MapKit, no SwiftUI): the models fill it, `MapSession`
// holds it, and the map host turns it into annotations and overlays by stable id, touching only what changed (DESIGN.md 3.1).
// None of these values carries the selected state: that is `MapSession.selection`, so a selection never rewrites a layer.

/// A search result's pin (3.2 "Result pin"). Drawn as a score plate; a result with no score yet draws "–".
public struct ResultPin: Equatable, Sendable, Identifiable {
    public var placeID: UUID
    public var coordinate: Coordinate
    /// The place's name, drawn under the pin while it is selected.
    public var name: String
    /// What VoiceOver reads: "Mesa Arch, sunrise 7:24 AM tomorrow, score 58, Good".
    public var accessibilityTitle: String
    /// 1 is the best. The ten best get `.defaultHigh` display priority, the rest `.defaultLow`.
    public var rank: Int
    public var score: Int?
    /// The window the score is for (the symbol on the plate).
    public var window: LightWindowKind?
    /// The window's start in the place's own clock format, shown on the selected plate ("7:24 AM").
    public var timeText: String?
    /// Dashed outline, in every state, matching the row's chip.
    public var isLowConfidence: Bool
    /// A bookmark badge at the top-trailing corner.
    public var isSaved: Bool

    public var id: UUID { placeID }

    public init(placeID: UUID, coordinate: Coordinate, name: String, accessibilityTitle: String? = nil, rank: Int, score: Int? = nil,
                window: LightWindowKind? = nil, timeText: String? = nil, isLowConfidence: Bool = false, isSaved: Bool = false) {
        self.placeID = placeID
        self.coordinate = coordinate
        self.name = name
        self.accessibilityTitle = accessibilityTitle ?? name
        self.rank = rank
        self.score = score
        self.window = window
        self.timeText = timeText
        self.isLowConfidence = isLowConfidence
        self.isSaved = isSaved
    }
}

/// A saved place that is not a current result, or one of the owner's own spots (3.2 "Saved place", "Own spot"). It carries no score.
public struct SavedPin: Equatable, Sendable, Identifiable {
    public var placeID: UUID
    public var coordinate: Coordinate
    public var name: String
    public var accessibilityTitle: String
    /// The SF Symbol of the place's category, white on the accent circle.
    public var symbolName: String
    /// An own spot: ink fill and a pin symbol, and draggable on Mac.
    public var isOwnSpot: Bool

    public var id: UUID { placeID }

    public init(placeID: UUID, coordinate: Coordinate, name: String, accessibilityTitle: String? = nil, symbolName: String = "mappin",
                isOwnSpot: Bool = false) {
        self.placeID = placeID
        self.coordinate = coordinate
        self.name = name
        self.accessibilityTitle = accessibilityTitle ?? name
        self.symbolName = symbolName
        self.isOwnSpot = isOwnSpot
    }
}

/// A stop of a trip (3.2 "Trip stop"). A place that is a stop of the open trip draws only as the stop.
public struct StopPin: Equatable, Sendable, Identifiable {
    public enum Role: String, Sendable {
        case stop
        case lodging
        case start
    }

    public var tripID: UUID
    public var stopID: UUID
    /// The place behind the stop, so a result or saved pin for the same place is dropped while the trip is open.
    public var placeID: UUID?
    public var coordinate: Coordinate
    public var name: String
    public var accessibilityTitle: String
    /// 1-based position within its day; drawn in the circle for `.stop`.
    public var number: Int
    public var role: Role
    /// The day (0-based) the stop belongs to.
    public var day: Int

    public var id: UUID { stopID }
    public var selection: MapSelection { .stop(tripID: tripID, stopID: stopID) }

    public init(tripID: UUID, stopID: UUID, placeID: UUID? = nil, coordinate: Coordinate, name: String, accessibilityTitle: String? = nil,
                number: Int, role: Role = .stop, day: Int) {
        self.tripID = tripID
        self.stopID = stopID
        self.placeID = placeID
        self.coordinate = coordinate
        self.name = name
        self.accessibilityTitle = accessibilityTitle ?? name
        self.number = number
        self.role = role
        self.day = day
    }
}

/// A drive between two stops, with its stored road path (3.4 "Route"). `isEstimated` legs have no road path: they are a straight
/// segment drawn dashed.
public struct LegValue: Equatable, Sendable, Identifiable {
    public enum Flag: String, Sendable {
        case tight
        case doesNotFit
    }

    public var id: String
    public var day: Int
    public var path: [Coordinate]
    public var isEstimated: Bool
    /// "1 h 28 min".
    public var durationText: String
    public var flag: Flag?
    /// The word beside the status symbol on a flagged leg's label ("Tight", "Does not fit").
    public var flagText: String?
    /// The stops at the two ends, when the model says which (a routed path ends near its stop, not on it). Without them the stops
    /// nearest the ends of the path are taken (`TripLayer.endStops(of:)`).
    public var fromStopID: UUID?
    public var toStopID: UUID?

    public init(id: String, day: Int, path: [Coordinate], isEstimated: Bool = false, durationText: String, flag: Flag? = nil,
                flagText: String? = nil, fromStopID: UUID? = nil, toStopID: UUID? = nil) {
        self.id = id
        self.day = day
        self.path = path
        self.isEstimated = isEstimated
        self.durationText = durationText
        self.flag = flag
        self.flagText = flagText
        self.fromStopID = fromStopID
        self.toStopID = toStopID
    }
}

/// The open trip: every stop and leg of every day, and which day is looked at.
public struct TripLayer: Equatable, Sendable {
    public var tripID: UUID
    public var activeDay: Int?
    public var stops: [StopPin]
    public var legs: [LegValue]
    public var selectedLegID: String?

    public init(tripID: UUID, activeDay: Int? = nil, stops: [StopPin] = [], legs: [LegValue] = [], selectedLegID: String? = nil) {
        self.tripID = tripID
        self.activeDay = activeDay
        self.stops = stops
        self.legs = legs
        self.selectedLegID = selectedLegID
    }

    public var activeStops: [StopPin] { stops.filter { activeDay == nil || $0.day == activeDay } }

    /// How near the end of a leg's path must be to a stop for the stop to be that end, in metres.
    public static let legEndMatchMeters = 300.0

    /// The stops at the two ends of `leg`: the ones it names, else the stops nearest the first and the last point of its path within
    /// `legEndMatchMeters`. Nil when an end has no stop, or both ends are one stop.
    public func endStops(of leg: LegValue) -> (from: StopPin, to: StopPin)? {
        func stop(named id: UUID?, near end: Coordinate?) -> StopPin? {
            if let id, let named = stops.first(where: { $0.stopID == id }) { return named }
            guard let end else { return nil }
            let nearest = stops.min { $0.coordinate.distance(to: end) < $1.coordinate.distance(to: end) }
            return nearest.flatMap { $0.coordinate.distance(to: end) <= Self.legEndMatchMeters ? $0 : nil }
        }
        guard let from = stop(named: leg.fromStopID, near: leg.path.first), let to = stop(named: leg.toStopID, near: leg.path.last),
              from.stopID != to.stopID else { return nil }
        return (from, to)
    }
}

/// Go, while a trip runs: the leg being driven, split at where you are.
public struct GoLayer: Equatable, Sendable {
    public var drivenPath: [Coordinate]
    public var remainingPath: [Coordinate]
    public var you: Coordinate?
    public var nextStop: Coordinate?

    public init(drivenPath: [Coordinate] = [], remainingPath: [Coordinate] = [], you: Coordinate? = nil, nextStop: Coordinate? = nil) {
        self.drivenPath = drivenPath
        self.remainingPath = remainingPath
        self.you = you
        self.nextStop = nextStop
    }
}

/// The pin the user dropped (3.2 "Dropped pin"): always selected, never clustered.
public struct DroppedPin: Equatable, Sendable {
    public var coordinate: Coordinate
    public var title: String

    public init(coordinate: Coordinate, title: String = "Dropped pin") {
        self.coordinate = coordinate
        self.title = title
    }
}

/// One line of the light-direction layer (3.4). The bearing is what is stored; the host works out where the line ends from the
/// camera when it settles.
public struct LightLine: Equatable, Sendable, Identifiable {
    public enum Kind: String, Sendable {
        case sunrise, sunset, sunNow, moonrise, moonset, milkyWayCore
    }

    public var kind: Kind
    /// Degrees clockwise from north.
    public var bearing: Double
    /// The label at the line's end: "7:24 AM · 119° ESE".
    public var labelText: String
    public var window: LightWindowKind?

    public var id: String { kind.rawValue }

    public init(kind: Kind, bearing: Double, labelText: String, window: LightWindowKind? = nil) {
        self.kind = kind
        self.bearing = bearing
        self.labelText = labelText
        self.window = window
    }
}

public struct LightDirectionLayer: Equatable, Sendable {
    public var origin: Coordinate
    public var lines: [LightLine]

    public init(origin: Coordinate, lines: [LightLine]) {
        self.origin = origin
        self.lines = lines
    }
}

/// One drawable imagery layer's tiles (E10 fills the catalogue; the host draws what it is given).
public struct ImageryChoice: Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    /// An `{x}/{y}/{z}` template, as `MKTileOverlay(urlTemplate:)` takes it.
    public var urlTemplate: String
    public var minimumZ: Int
    public var maximumZ: Int
    public var alpha: Double
    public var attribution: String

    public init(id: String, name: String, urlTemplate: String, minimumZ: Int = 0, maximumZ: Int = 8, alpha: Double = 0.6,
                attribution: String = "") {
        self.id = id
        self.name = name
        self.urlTemplate = urlTemplate
        self.minimumZ = minimumZ
        self.maximumZ = maximumZ
        self.alpha = alpha
        self.attribution = attribution
    }
}

/// Everything the map draws, by layer (E1): results, saved, trip, go, dropped pin, light direction, area outline, imagery.
public struct MapLayers: Equatable, Sendable {
    public var results: [ResultPin]
    public var saved: [SavedPin]
    public var trip: TripLayer?
    public var go: GoLayer?
    public var droppedPin: DroppedPin?
    public var lightDirection: LightDirectionLayer?
    /// The searched area's rings, each a closed outline.
    public var areaOutline: [[Coordinate]]
    public var imagery: ImageryChoice?

    public static let empty = MapLayers()

    public init(results: [ResultPin] = [], saved: [SavedPin] = [], trip: TripLayer? = nil, go: GoLayer? = nil,
                droppedPin: DroppedPin? = nil, lightDirection: LightDirectionLayer? = nil, areaOutline: [[Coordinate]] = [],
                imagery: ImageryChoice? = nil) {
        self.results = results
        self.saved = saved
        self.trip = trip
        self.go = go
        self.droppedPin = droppedPin
        self.lightDirection = lightDirection
        self.areaOutline = areaOutline
        self.imagery = imagery
    }
}
