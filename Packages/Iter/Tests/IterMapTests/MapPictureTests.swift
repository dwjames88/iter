import CoreGraphics
import Foundation
import IterFeatures
import Testing
@testable import IterMap

/// The clusterer keeps room for each family's widest picture (`ClusterFootprints`), and the camera rules keep room for a selected pin
/// (`MapSession.selectedFootprint`). Both must hold what is drawn: a picture larger than its room would be cut by the framing area the
/// rules say it is inside, or lie on its neighbour. (A fit measures the pictures themselves, `CameraFramingHostTests`.)
@MainActor
@Suite struct MapPictureTests {
    func key(_ content: PinContent) -> PinBitmapKey {
        PinBitmapKey(content: content, environment: PinEnvironment(scheme: .light, increasedContrast: false, sizeBucket: .standard, scale: 3))
    }

    /// What the rendered bitmap covers around its anchor.
    func extent(_ content: PinContent) -> MapEdgeInsets {
        let pin = PinBitmapCache(limit: 20).pin(for: key(content))
        return MapEdgeInsets(top: Double(pin.anchor.y), leading: Double(pin.anchor.x), bottom: Double(pin.image.size.height - pin.anchor.y),
                             trailing: Double(pin.image.size.width - pin.anchor.x))
    }

    func holds(_ footprint: PinClusterer.Footprint, _ content: PinContent, _ what: String) {
        let e = extent(content)
        #expect(e.top <= -footprint.minY + 0.5 && e.leading <= -footprint.minX + 0.5 && e.bottom <= footprint.maxY + 0.5 && e.trailing <= footprint.maxX + 0.5,
                "\(what): the picture covers \(e) and its footprint is \(footprint)")
    }

    func holds(_ footprint: MapEdgeInsets, _ content: PinContent, _ what: String) {
        let e = extent(content)
        #expect(e.top <= footprint.top + 0.5 && e.leading <= footprint.leading + 0.5 && e.bottom <= footprint.bottom + 0.5 && e.trailing <= footprint.trailing + 0.5,
                "\(what): the picture covers \(e) and its footprint is \(footprint)")
    }

    @Test func aResultAndItsClusterFitTheirFootprint() {
        let footprint = ClusterFootprints.all(factor: 1)["result"]!
        let r = PinContent.Result(score: 100, window: .goldenEvening, timeText: nil, lowConfidence: false, saved: true)
        holds(footprint, PinContent(kind: .result(r)), "a result")
        holds(footprint, PinContent(kind: .cluster(.result, count: 120, bestScore: 100)), "a result cluster")
    }

    @Test func aSavedPlaceAndItsClusterFitTheirFootprint() {
        let footprint = ClusterFootprints.all(factor: 1)["saved"]!
        holds(footprint, PinContent(kind: .saved(symbol: "mappin", ownSpot: true)), "a saved place")
        holds(footprint, PinContent(kind: .cluster(.saved, count: 120, bestScore: nil)), "a saved cluster")
    }

    /// Every label a cluster of stops can have: ranges, lists, "+N", the bed and the house, one or two digits.
    func labels() -> [StopClusterLabel] {
        let numbers: [[Int]] = [[3], [3, 4, 5], [1, 9], [2, 5, 7], [10, 12, 14], [88, 90, 99], [10, 12, 14, 16], [11, 33, 55, 77, 88, 99],
                                [10, 12, 14, 16, 18, 20, 22, 24, 26, 28, 30, 32], Array(1...99), []]
        return numbers.flatMap { n in [(false, false), (true, false), (false, true), (true, true)].map { StopClusterLabel(numbers: n, hasLodging: $0.0, hasStart: $0.1) } }
    }

    /// C3: on iOS the capsule is 13 pt text and came out 141 wide against a footprint of 120. One function says how wide a capsule is
    /// (`StopClusterLabel.capsuleWidth`), the drawing is framed to it and the family's footprint is its widest label's.
    @Test func everyStopClusterTheLabelsCanMakeFitsTheStopFamilysFootprint() {
        let footprints = ClusterFootprints.all(factor: 1)
        holds(footprints["stop"]!, PinContent(kind: .stop(number: 12, role: .stop, otherDay: false)), "a stop")
        for label in labels() where !(label.numbers.isEmpty && !label.hasLodging && !label.hasStart) {
            holds(footprints["stop"]!, PinContent(kind: .stopCluster(label, otherDay: false)), "\(label.text) \(label.symbols)")
            holds(footprints["stop-dim"]!, PinContent(kind: .stopCluster(label, otherDay: true)), "\(label.text) \(label.symbols) on another day")
        }
        // The two cases that failed on iOS.
        holds(footprints["stop"]!, PinContent(kind: .stopCluster(StopClusterLabel(numbers: [10, 12, 14, 16, 18, 20, 22, 24, 26, 28, 30, 32],
                                                                                  hasLodging: true, hasStart: false), otherDay: true)), "10, 12 +10 with lodging")
        holds(footprints["stop"]!, PinContent(kind: .stopCluster(StopClusterLabel(numbers: [10, 12, 14], hasLodging: true, hasStart: true), otherDay: false)),
              "10, 12, 14 with lodging and start")
    }

    @Test func theDrawnCapsuleIsAsWideAsTheFunctionSaysAndItsHalo() {
        for label in labels() where !label.text.isEmpty {
            let drawn = extent(PinContent(kind: .stopCluster(label, otherDay: false)))
            let content = PinContent(kind: .stopCluster(label, otherDay: false))
            #expect(abs(drawn.leading + drawn.trailing - (label.capsuleWidth + 2 * Double(content.padding))) < 1, "\(label.text): drawn \(drawn.leading + drawn.trailing), function \(label.capsuleWidth)")
        }
    }

    @Test func noLabelIsWiderThanTheWidestAndNoneIsNarrowerThanItIsHigh() {
        let widest = StopClusterLabel.widest.capsuleWidth
        print("stop-cluster: the widest capsule is \(widest) pt (\(StopClusterLabel.widest.text) \(StopClusterLabel.widest.symbols)); \"10, 12, 14\" with the bed and the house is \(StopClusterLabel(numbers: [10, 12, 14], hasLodging: true, hasStart: true).capsuleWidth), \"10, 12 +10\" with the bed \(StopClusterLabel(numbers: [10, 12, 14, 16, 18, 20, 22, 24, 26, 28, 30, 32], hasLodging: true, hasStart: false).capsuleWidth)")
        for label in labels() {
            #expect(label.capsuleWidth <= widest, "\(label.text) \(label.symbols): \(label.capsuleWidth) against \(widest)")
            #expect(label.capsuleWidth >= Double(PinMetrics.stopClusterHeight))
        }
    }

    @Test func theSelectedPinsFootprintHoldsItsPlateAndName() {
        // `MapSession.selectedFootprint` (3.7 acceptance 2): the widest plate and a two-line name.
        let r = PinContent.Result(score: 100, window: .goldenEvening, timeText: "12:44 PM", lowConfidence: false, saved: true)
        let content = PinContent(kind: .result(r), isSelected: true, name: "Mesa Arch, Canyonlands National Park, a name that takes two lines")
        holds(MapSession.defaultSelectedFootprint, content, "a selected result with its name")
        let above = PinContent(kind: .result(r), isSelected: true, name: "Mesa Arch, Canyonlands National Park, a name that takes two lines", nameAbove: true)
        holds(MapSession.nameAboveSelectedFootprint, above, "a selected result with its name above")
    }
}
