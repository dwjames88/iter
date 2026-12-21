import CoreGraphics
import Foundation
import IterFeatures
import Testing
@testable import IterMap

/// `MapPicture` (IterFeatures) is the room the camera rules keep for each pin's picture; `IterMap` draws the pictures. The two must
/// agree: a picture larger than its footprint would be cut by the framing area the rules say it is inside.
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

    func holds(_ footprint: MapEdgeInsets, _ content: PinContent, _ what: String) {
        let e = extent(content)
        #expect(e.top <= footprint.top + 0.5 && e.leading <= footprint.leading + 0.5 && e.bottom <= footprint.bottom + 0.5 && e.trailing <= footprint.trailing + 0.5,
                "\(what): the picture covers \(e) and its footprint is \(footprint)")
    }

    @Test func aResultAndItsClusterFitTheirFootprint() {
        let r = PinContent.Result(score: 100, window: .goldenEvening, timeText: nil, lowConfidence: false, saved: true)
        holds(MapPicture.result, PinContent(kind: .result(r)), "a result")
        holds(MapPicture.result, PinContent(kind: .cluster(.result, count: 120, bestScore: 100)), "a result cluster")
    }

    @Test func aSavedPlaceAndItsClusterFitTheirFootprint() {
        holds(MapPicture.saved, PinContent(kind: .saved(symbol: "mappin", ownSpot: true)), "a saved place")
        holds(MapPicture.saved, PinContent(kind: .cluster(.saved, count: 120, bestScore: nil)), "a saved cluster")
    }

    @Test func aStopAndTheWidestStopClusterFitTheirFootprint() {
        holds(MapPicture.stop, PinContent(kind: .stop(number: 12, role: .stop, otherDay: false)), "a stop")
        holds(MapPicture.stop, PinContent(kind: .stopCluster(StopClusterLabel(numbers: [3, 4, 5], hasLodging: false, hasStart: false), otherDay: false)), "3-5")
        holds(MapPicture.stop, PinContent(kind: .stopCluster(StopClusterLabel(numbers: [10, 12, 14, 16, 18, 20, 22, 24, 26, 28, 30, 32],
                                                                              hasLodging: true, hasStart: false), otherDay: true)), "10, 12 +10 with lodging")
        holds(MapPicture.stop, PinContent(kind: .stopCluster(StopClusterLabel(numbers: [10, 12, 14], hasLodging: true, hasStart: true), otherDay: false)),
              "10, 12, 14 with lodging and start")
    }

    @Test func theDroppedPinFitsItsFootprint() {
        holds(MapPicture.dropped, PinContent(kind: .dropped, isSelected: true), "the dropped pin")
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
