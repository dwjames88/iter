#if DEBUG || ITER_RIG
import Foundation
import IterFeatures
import IterModel
import IterStore

/// `-IterSeedPins N`: puts N synthetic saved places on the Find map so panning and zooming can be timed with a known load
/// (40, 500 and 2,000 are the sizes the rig's docs use). Compiled into Debug and `ITER_RIG` builds only, and refuses to run
/// unless the store is in memory, so it can never write into a real library.
///
/// The places are saved places of origin Apple Maps, so the Find map draws each as one `Annotation` that never clusters (the
/// worst case for the map: this is the load a library with that many saved places puts on it). They are spread by a fixed
/// pseudo-random sequence over a square, so every run draws the same map.
///
/// | Switch | Effect |
/// |---|---|
/// | `-IterSeedPins N` | N places (1 to 20,000) |
/// | `-IterSeedPinsSpan degrees` | the square's side in degrees of latitude. Default: the `-IterMapCamera` span, else 0.5 |
/// | centre | the `-IterMapCamera` centre, else `-IterLocation`, else Moab, Utah |
///
/// Use it with `-IterMapCamera <centre lat>,<lon>,<span>` using the same centre and span, so every pin is in the first view.
@MainActor
enum PinLoad {
    static let maximum = 20_000

    static func count(in arguments: [String]) -> Int? {
        guard let i = arguments.firstIndex(of: "-IterSeedPins"), i + 1 < arguments.count, let n = Int(arguments[i + 1]), n > 0 else { return nil }
        return min(n, maximum)
    }

    /// Seeds the places if the switch is present. Call after the container is built and before any model reads the library.
    static func seedIfRequested(_ container: AppContainer) {
        let arguments = container.options.arguments
        guard let n = count(in: arguments) else { return }
        // The map probe seeds its own pins through `MapDebugHandle` and never reads the store, so saving N places there would only
        // cost time (23 s at 2,000).
        if MapProbe.isRequested {
            print("iter-rig: -IterSeedPins: the map probe seeds the map itself; the store is not seeded")
            return
        }
        guard container.options.inMemoryStore else {
            print("iter-rig: -IterSeedPins ignored (it needs -IterInMemoryStore YES)")
            return
        }
        let (centre, span) = frame(arguments: arguments, location: container.options.fixedLocation)
        let started = Date()
        var rng = SplitMix64(seed: 0x17E2_2026)
        let categories = PlaceCategory.allCases
        for i in 0..<n {
            let lat = centre.latitude + (Double.unit(&rng) - 0.5) * span
            let lon = centre.longitude + (Double.unit(&rng) - 0.5) * span / max(0.2, cos(centre.latitude * .pi / 180))
            let place = Place(externalID: "rig-pin-\(i)", name: "Rig place \(i + 1)", locality: "Synthetic",
                              coordinate: Coordinate(latitude: lat, longitude: lon), timeZoneIdentifier: "America/Denver",
                              category: categories[i % categories.count], origin: .appleMaps)
            container.library.places.setSaved(place, true)
        }
        container.library.flush()
        let ms = Date().timeIntervalSince(started) * 1000
        let line = "iter-rig: seeded \(n) pins around \(centre.latitude),\(centre.longitude) over \(span) degrees in \(String(format: "%.0f", ms)) ms"
        print(line)
        fflush(stdout)
    }

    private static func frame(arguments: [String], location: Coordinate?) -> (Coordinate, Double) {
        func value(_ key: String) -> String? {
            guard let i = arguments.firstIndex(of: key), i + 1 < arguments.count else { return nil }
            return arguments[i + 1]
        }
        var centre = location ?? Coordinate(latitude: 38.5733, longitude: -109.5498)
        var span = 0.5
        if let parts = value("-IterMapCamera")?.split(separator: ",").compactMap({ Double($0) }), parts.count == 3 {
            centre = Coordinate(latitude: parts[0], longitude: parts[1])
            span = parts[2]
        }
        if let s = value("-IterSeedPinsSpan").flatMap(Double.init), s > 0 { span = s }
        return (centre, span)
    }
}

/// A small deterministic generator, so the same N always lands on the same coordinates.
private struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

private extension Double {
    static func unit(_ rng: inout SplitMix64) -> Double { Double(rng.next() >> 11) / Double(1 << 53) }
}
#endif
