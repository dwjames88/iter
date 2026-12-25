import CoreGraphics
import Foundation
import IterFeatures
import IterModel
import MapKit
import Testing
@testable import IterMap

/// What the owner saw in the pictures of candidate 5 (25 December): a capsule "bed house" at Great Falls with nothing at the lodge, 96 pt
/// from it; a capsule "3-5" at Libby that also named Spokane, 68 pt away, where the road ran on to a place with no pin; a capsule "1 house"
/// at Great Falls that named Logan Pass, 100 pt away. The rule, ruled the same day (truth over tidiness), at the camera actually drawn:
/// - **a.** every pin or capsule stands within touching distance of EVERY stop it names;
/// - **b.** a stop no capsule covers has its own pin at its own place, lying on another picture if it must;
/// - **c.** every drive's line ends at a picture that names that stop;
/// - **d.** when two pictures must lie on each other, which is on top is fixed: the selected one, then the day's stops, then the others, and
///   within a tier the earlier stop.
/// `PinAudit` reads the specs the engine hands MapKit and the camera drawn, and is the one measure here, in the trace, and for the eye.
@MainActor
@Suite struct PinsStandAtTheirStopsTests {
    let fixture = LegEndsMontanaTests()

    /// A state of the app the owner saw, and the camera it settled on (from the `-IterMapCameraTrace` line "settled", the iPhone 17 Pro's
    /// map of 402 by 874 pt, or the Mac window's).
    struct State: Sendable {
        var name: String
        /// The selected day (0-based), or nil for all.
        var day: Int?
        /// The stop that is selected (its number), if any.
        var selected: Int?
        var centre: (lat: Double, lon: Double)
        /// The zoom bucket the app drew it at, and how far into it (the trace's "bucket -59 at 0.99 of it"): the fit leaves the camera a hair
        /// inside a bucket's edge, so the arrangement drawn can be the one of the next bucket out.
        var bucket: Int
        var phase: Double
        var map: CGSize
    }

    static let states: [State] = [
        // The summary at the small detent, Saturday (3b-summary-small.png), the camera that settled in the run of 25 December
        // (`red-3b-summary-small.applog`: "pins [1] capsules [[0,2]: 2 107 pt AWAY | [3,4,5]: 5 70 pt AWAY]"): the lodge named from Great Falls,
        // 107 pt away, and Spokane from Libby, 70 pt away.
        State(name: "iPhone summary small", day: 0, selected: nil, centre: (48.0801, -112.4175), bucket: -59, phase: 0.99, map: CGSize(width: 402, height: 874)),
        // The lodge's card at the medium detent (7-camera-proof-medium.png; "pins [2] capsules [[0,1]: 1 115 pt AWAY | [3,4,5]: 5 83 pt AWAY]"):
        // Logan Pass named from Great Falls, 115 pt away, and Spokane from Libby, 83 pt away.
        State(name: "iPhone lodge card medium", day: 0, selected: 2, centre: (44.8824, -112.6497), bucket: -58, phase: 0.99, map: CGSize(width: 402, height: 874)),
        // Sunday at the medium detent (1d-trip-day2-medium.png; "pins [4,5] capsules [[0,1]: 1 91 pt AWAY | [2,3]: 3 37 pt at]").
        State(name: "iPhone day 2 medium", day: 1, selected: nil, centre: (44.0025, -113.2326), bucket: -59, phase: 0.64, map: CGSize(width: 402, height: 874)),
        // The Mac window at 1280 by 820 with the lodge's card (04-stop-card-lodge-light-1280x820.png): to be set from the Mac's own trace.
        State(name: "Mac lodge card 1280x820", day: 0, selected: 2, centre: (44.8331, -112.4926), bucket: -58, phase: 0.99, map: CGSize(width: 402, height: 874)),
    ]

    /// The camera of a state, `phase` of the way through its zoom bucket (the bucket the app drew; the phase it drew at is `state.phase`).
    func camera(_ state: State, phase: Double? = nil, bucket: Int? = nil, turned: Bool = false) -> ClusterEngine.Camera {
        let ppm = pow(2, (Double(bucket ?? state.bucket) + (phase ?? state.phase)) / PinClusterer.bucketsPerZoomLevel)
        let size = MKMapSize(width: Double(state.map.width) / ppm, height: Double(state.map.height) / ppm)
        let centre = MKMapPoint(CLLocationCoordinate2D(latitude: state.centre.lat, longitude: state.centre.lon))
        return ClusterEngine.Camera(visible: MKMapRect(x: centre.x - size.width / 2, y: centre.y - size.height / 2, width: size.width, height: size.height),
                                    pointsPerMapPoint: ppm, turned: turned)
    }

    struct Arranged {
        var layer: TripLayer
        var handed: [AnnotationSpec]
        var camera: ClusterEngine.Camera
        var engine: ClusterEngine
    }

    /// What the controller tells the engine about a picture that never clusters (the selected pin, a leg's label): the size of its bitmap.
    static func box(_ spec: AnnotationSpec) -> PinClusterer.Box? {
        let pin = PinBitmapCache().pin(for: PinBitmapKey(content: spec.content, environment: .default))
        let size = pin.image.size
        return PinClusterer.Box(minX: -Double(pin.anchor.x), maxX: Double(size.width - pin.anchor.x), minY: -Double(pin.anchor.y), maxY: Double(size.height - pin.anchor.y))
    }

    /// The Montana sample's one saved place: Kootenai Falls, the skipped stop's own spot, drawn as a saved pin beside Libby. It is placed
    /// between the day's stops and the other days' (the families' order), so it is in the way of Libby's capsule as in the app.
    static let kootenai = SavedPin(placeID: UUID(), coordinate: Coordinate(latitude: 48.4953, longitude: -115.6843), name: "Kootenai Falls", symbolName: "mountain.2", isOwnSpot: true)

    /// The engine as the map controller sets it up for `layer` with `selection`.
    func makeEngine(for layer: TripLayer, selection: MapSelection?, saved: [SavedPin] = [PinsStandAtTheirStopsTests.kootenai]) -> ClusterEngine {
        let engine = ClusterEngine()
        engine.setPlaces(Camera.specs(MapLayers(saved: saved, trip: layer), selection: selection), sizeFactor: 1, box: Self.box)
        return engine
    }

    func arrange(day: Int?, selected: Int?, camera: ClusterEngine.Camera) -> Arranged {
        let layer = fixture.layer(activeDay: day)
        let engine = makeEngine(for: layer, selection: selected.flatMap { n in layer.stops.first { $0.number == n }?.selection })
        return Arranged(layer: layer, handed: engine.handOver(camera), camera: camera, engine: engine)
    }

    func words(_ n: PinAudit.Naming) -> String {
        switch n.picture {
        case .pin: "stop \(n.number) has its own pin"
        case .capsule(let numbers): "stop \(n.number) is named by the capsule of \(numbers) \(Int(n.offset.rounded())) pt from its place"
        case .none: "stop \(n.number) is named by nothing"
        }
    }

    // MARK: a and b: every stop is named where it is, at the exact cameras of the owner's pictures

    @Test func everyStopIsNamedWhereItIsAtTheCamerasOfThePictures() {
        for state in Self.states {
            for phase in [state.phase, 0.0, 0.5, 0.99] {
                let a = arrange(day: state.day, selected: state.selected, camera: camera(state, phase: phase))
                for naming in PinAudit.faults(PinAudit.namings(of: a.layer, handed: a.handed, camera: a.camera)) {
                    Issue.record("\(state.name), \(phase) of a bucket in: \(words(naming))")
                }
            }
        }
    }

    @Test func everyStopIsNamedWhereItIsAtEveryZoomForEveryDayAndSelection() {
        // The pictures' cameras and the cameras between a street and the continent, in a quarter zoom level's steps and a half of one.
        for day in [1, 0, nil] as [Int?] {
            for selected in [nil, 0, 1, 2, 3, 4, 5] as [Int?] {
                for steps in stride(from: -16, through: 24, by: 2) {
                    let state = State(name: "Montana", day: day, selected: selected, centre: (44.8331, -112.4926), bucket: -58, phase: 0.5, map: CGSize(width: 402, height: 874))
                    let a = arrange(day: day, selected: selected, camera: camera(state, phase: 0.5, bucket: -58 + steps))
                    for naming in PinAudit.faults(PinAudit.namings(of: a.layer, handed: a.handed, camera: a.camera)) {
                        Issue.record("day \(day.map { String($0 + 1) } ?? "all"), selected \(selected.map(String.init) ?? "none"), \(steps) buckets: \(words(naming))")
                    }
                }
            }
        }
    }

    @Test func aTiltedOrTurnedMapNamesEveryStopWhereItIsToo() {
        for day in [1, 0, nil] as [Int?] {
            for steps in stride(from: -8, through: 16, by: 4) {
                let state = State(name: "Montana", day: day, selected: nil, centre: (44.8331, -112.4926), bucket: -58, phase: 0.5, map: CGSize(width: 402, height: 874))
                let a = arrange(day: day, selected: nil, camera: camera(state, phase: 0.5, bucket: -58 + steps, turned: true))
                for naming in PinAudit.faults(PinAudit.namings(of: a.layer, handed: a.handed, camera: a.camera)) {
                    Issue.record("turned, day \(day.map { String($0 + 1) } ?? "all"), \(steps) buckets: \(words(naming))")
                }
            }
        }
    }

    /// Many stops over many zooms: the same rule on a trip nobody drew by hand.
    @Test func aScatteredTripIsNamedWhereItIsAtEveryZoom() {
        var rng = SplitMix64(seed: 0x25_12_2026)
        for trial in 0..<6 {
            let id = UUID()
            let count = 8 + trial * 6
            let pins: [StopPin] = (0..<count).map { i in
                let role: StopPin.Role = i == 0 ? .start : (i % 5 == 3 ? .lodging : .stop)
                let c = Camera.coordinate((Double.unit(&rng) - 0.5) * 900, (Double.unit(&rng) - 0.5) * 600)
                return StopPin(tripID: id, stopID: UUID(), coordinate: c, name: "S\(i)", number: i, role: role, day: i * 3 / count)
            }
            for day in [0, 1, nil] as [Int?] {
                let layer = TripLayer(tripID: id, activeDay: day, stops: pins, legs: [])
                for zoom in stride(from: -8, through: 8, by: 2) {
                    let selected = trial % 2 == 0 ? pins[(trial * 3) % count].selection : nil
                    let engine = makeEngine(for: layer, selection: selected, saved: [])
                    let cam = Camera.camera(width: 1280, height: 820, zoom: zoom)
                    let handed = engine.handOver(cam)
                    for naming in PinAudit.faults(PinAudit.namings(of: layer, handed: handed, camera: cam)) {
                        Issue.record("trial \(trial) (\(count) stops), day \(day.map { String($0 + 1) } ?? "all"), zoom \(zoom): \(words(naming))")
                    }
                }
            }
        }
    }

    // MARK: c: a drive ends at a picture that names that stop

    @Test func everyDrawnDriveEndsAtAPictureThatNamesItsStop() {
        for state in Self.states {
            let a = arrange(day: state.day, selected: state.selected, camera: camera(state))
            let namings = Dictionary(PinAudit.namings(of: a.layer, handed: a.handed, camera: a.camera).map { ($0.stopID, $0) }, uniquingKeysWith: { first, _ in first })
            for leg in a.layer.legs {
                let drawn = RouteOverlayProvider.path(of: leg, in: a.layer, clusters: a.engine.stopClusters)
                guard !drawn.isEmpty, let ends = a.layer.endStops(of: leg) else { continue }
                for (stop, own, shown) in [(ends.from, leg.path.first, drawn.first), (ends.to, leg.path.last, drawn.last)] {
                    guard let naming = namings[stop.stopID], naming.inView else { continue }
                    #expect(naming.stands, "\(state.name), drive \(leg.id): its end at stop \(stop.number) is not at a picture that names it: \(words(naming))")
                    // An end that moved lies at the coordinate of the picture that names its stop, and no other.
                    if shown != own {
                        let id = "stop:\(stop.stopID.uuidString)"
                        let picture = a.handed.first { $0.id == id } ?? a.handed.first { ($0.clusterMembers ?? []).contains(id) }
                        #expect(picture?.coordinate == shown, "\(state.name), drive \(leg.id): its end at stop \(stop.number) moved to a place that is not where the picture naming that stop stands")
                    }
                }
            }
        }
    }

    // MARK: d: which of two pictures that lie on each other is on top

    /// The draw order of the picture that names a stop: its pin, or the capsule it is in.
    func zOrder(ofStop number: Int, in a: Arranged) -> Float {
        let id = "stop:\(a.layer.stops.first { $0.number == number }!.stopID.uuidString)"
        return (a.handed.first { $0.id == id } ?? a.handed.first { ($0.clusterMembers ?? []).contains(id) })?.zOrder ?? -1
    }

    @Test func theSelectedThenTheDaysStopsThenTheOthersAndWithinATierTheEarlierStopIsOnTop() {
        // Saturday, the lodge selected: the selected pin is above every other picture.
        let saturday = arrange(day: 0, selected: 2, camera: camera(Self.states[1], phase: 0))
        #expect(zOrder(ofStop: 2, in: saturday) == 1000, "the selected stop is on top of everything")
        for other in [0, 1, 3, 4, 5] { #expect(zOrder(ofStop: other, in: saturday) < 1000) }
        // Saturday's stops (0, 1, the lodge) lie above Sunday's (3 to 5), and within a tier the earlier stop is above the later.
        let day = arrange(day: 0, selected: nil, camera: camera(Self.states[0], phase: 0))
        // (Two stops of one capsule are one picture, at one place in the order.)
        #expect(zOrder(ofStop: 0, in: day) > zOrder(ofStop: 1, in: day) && zOrder(ofStop: 1, in: day) >= zOrder(ofStop: 2, in: day),
                "within the day's tier the earlier stop is above the later")
        #expect(zOrder(ofStop: 2, in: day) > zOrder(ofStop: 3, in: day), "the day's stops are above the other days'")
        #expect(zOrder(ofStop: 3, in: day) >= zOrder(ofStop: 4, in: day) && zOrder(ofStop: 4, in: day) >= zOrder(ofStop: 5, in: day)
                && zOrder(ofStop: 3, in: day) > zOrder(ofStop: 5, in: day), "within the other days' tier the earlier stop is above the later")
        // Every stop's picture is above a saved place (500): Kootenai Falls' pin never hides a number of the trip.
        for number in 0...5 { #expect(zOrder(ofStop: number, in: day) > 500, "stop \(number) is drawn above a saved place") }
        // Sunday: the lodge, where the day leaves from, is the day's; Logan Pass and Great Falls are the other day's.
        let sunday = arrange(day: 1, selected: nil, camera: camera(Self.states[2], phase: 0))
        #expect(zOrder(ofStop: 5, in: sunday) > zOrder(ofStop: 1, in: sunday) && zOrder(ofStop: 2, in: sunday) > zOrder(ofStop: 0, in: sunday))
        #expect(zOrder(ofStop: 4, in: sunday) > zOrder(ofStop: 5, in: sunday), "within the day's tier the earlier stop is above the later")
    }

    @Test func theOrderTwoOverlappingPicturesAreDrawnInIsTheSameAtTheSameCameraInTwoLayouts() {
        let state = Self.states[0]
        let first = arrange(day: state.day, selected: nil, camera: camera(state))
        // A second layout from scratch, with its stops handed over in another order: the order of the pictures does not depend on it.
        var layer = fixture.layer(activeDay: state.day)
        layer.stops.reverse()
        let second = makeEngine(for: layer, selection: nil).handOver(camera(state))
        let a = Dictionary(first.handed.filter { $0.id.hasPrefix("stop:") || $0.id.hasPrefix("cluster:") }.map { ($0.id, $0.zOrder) }, uniquingKeysWith: { x, _ in x })
        let b = Dictionary(second.filter { $0.id.hasPrefix("stop:") || $0.id.hasPrefix("cluster:") }.map { ($0.id, $0.zOrder) }, uniquingKeysWith: { x, _ in x })
        #expect(!a.isEmpty)
        for (id, z) in a { if let other = b[id] { #expect(z == other, "\(id.suffix(6)) is drawn at \(z) in one layout and \(other) in the other") } }
    }
}
