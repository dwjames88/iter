import Foundation
import IterFeatures
import IterModel
@testable import IterMap

/// Which configuration the tests were built in, for the `map-measure:` lines.
enum BuildKind {
    static var name: String {
        #if DEBUG
        "debug"
        #else
        "release"
        #endif
    }
}

enum Fixtures {
    static let moab = Coordinate(latitude: 38.5733, longitude: -109.5498)

    static func result(_ id: UUID = UUID(), rank: Int = 1, score: Int? = 58, at c: Coordinate = moab, saved: Bool = false,
                       low: Bool = false, window: LightWindowKind? = .goldenMorning) -> ResultPin {
        ResultPin(placeID: id, coordinate: c, name: "Mesa Arch", accessibilityTitle: "Mesa Arch, sunrise 7:24 AM tomorrow, score 58, Good",
                  rank: rank, score: score, window: window, timeText: "7:24 AM", isLowConfidence: low, isSaved: saved)
    }

    static func saved(_ id: UUID = UUID(), at c: Coordinate = moab, own: Bool = false) -> SavedPin {
        SavedPin(placeID: id, coordinate: c, name: "Spot", symbolName: own ? "mappin" : "mountain.2", isOwnSpot: own)
    }

    static func trip(stops: [(UUID?, Int, Int)] = [], legs: [LegValue] = [], activeDay: Int? = 0) -> (TripLayer, [StopPin]) {
        let trip = UUID()
        let pins = stops.enumerated().map { i, s in
            StopPin(tripID: trip, stopID: UUID(), placeID: s.0, coordinate: Coordinate(latitude: 38.5 + Double(i) * 0.01, longitude: -109.5),
                    name: "Stop \(i + 1)", number: s.1, day: s.2)
        }
        return (TripLayer(tripID: trip, activeDay: activeDay, stops: pins, legs: legs), pins)
    }

    /// 2,000 result pins spread over a square, by the rig's own sequence.
    static func results(_ n: Int, span: Double = 0.5) -> [ResultPin] {
        var rng = SplitMix64(seed: 0x17E2_2026)
        return (0..<n).map { i in
            let c = Coordinate(latitude: moab.latitude + (Double.unit(&rng) - 0.5) * span,
                               longitude: moab.longitude + (Double.unit(&rng) - 0.5) * span / 0.78)
            return ResultPin(placeID: MapDebugHandle.id(i), coordinate: c, name: "P\(i)", rank: i + 1, score: Int(Double.unit(&rng) * 100),
                             window: .goldenEvening, timeText: "7:24 AM")
        }
    }
}
