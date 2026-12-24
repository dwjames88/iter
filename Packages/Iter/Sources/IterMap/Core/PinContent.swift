import CoreGraphics
import Foundation
import IterFeatures
import IterModel

/// What one annotation looks like, as a value. It is the whole of a bitmap's identity apart from the environment, so two pins with
/// equal content share one cached image (DESIGN.md 3.2: "cached by kind, score, window symbol, time text, state, colour scheme,
/// contrast, size bucket"). Nothing here is per-place except a selected pin's name, so the cache fills with the few hundred
/// looks a result set needs, not with one image per place.
struct PinContent: Hashable, Sendable {
    /// The families that show a count. A cluster of trip stops shows its stops' numbers instead (`stopCluster`).
    enum ClusterFamily: Hashable, Sendable {
        case result
        case saved
    }

    struct Result: Hashable, Sendable {
        var score: Int?
        var window: LightWindowKind?
        /// Drawn only on the selected plate, so it is nil unless selected: an unselected pin's image does not depend on it.
        var timeText: String?
        var lowConfidence: Bool
        var saved: Bool
    }

    enum Kind: Hashable, Sendable {
        case result(Result)
        case saved(symbol: String, ownSpot: Bool)
        case dropped
        case stop(number: Int, role: StopPin.Role, otherDay: Bool)
        case cluster(ClusterFamily, count: Int, bestScore: Int?)
        /// A cluster of trip stops: a capsule 32 high in the stop's style that names the stops in it, never how many (3.3).
        case stopCluster(StopClusterLabel, otherDay: Bool)
        case legLabel(text: String, flag: LegValue.Flag?, flagText: String?)
        /// The bearing in degrees, rounded to a multiple of 5, so a leg's mark is one of 72 images.
        case legDirection(bearing: Int)
        case lightLabel(text: String, window: LightWindowKind?)
    }

    var kind: Kind
    var isSelected = false
    /// The place's name under (or over) a selected pin. Nil unless selected.
    var name: String?
    /// Above the pin while the light-direction rays are drawn, so they do not cross it.
    var nameAbove = false

    /// Plates in the 12-hour clock are 128 wide when selected, 106 in the 24-hour clock. A time with letters in it ("7:24 AM") is a
    /// 12-hour time.
    var usesTwelveHourClock: Bool {
        guard case .result(let r) = kind, let text = r.timeText else { return true }
        return text.contains { $0.isLetter }
    }

    /// The part of the bitmap that is the pin body: plate (and tail) or circle.
    var bodySize: CGSize {
        switch kind {
        case .result:
            if isSelected {
                let w = usesTwelveHourClock ? PinMetrics.selectedPlateWidth12h : PinMetrics.selectedPlateWidth24h
                return CGSize(width: w, height: PinMetrics.selectedPlateHeight + PinMetrics.tail.height)
            }
            return CGSize(width: PinMetrics.resultPlate.width, height: PinMetrics.resultPlate.height + PinMetrics.tail.height)
        case .saved, .dropped, .stop:
            let d = isSelected ? PinMetrics.circleSelected : PinMetrics.circle
            return CGSize(width: d, height: d)
        case .cluster(let family, _, _):
            return family == .result ? PinMetrics.clusterCapsule : CGSize(width: PinMetrics.clusterCircle, height: PinMetrics.clusterCircle)
        case .stopCluster(let label, _):
            return CGSize(width: label.capsuleWidth, height: PinMetrics.stopClusterHeight)
        case .legDirection:
            return CGSize(width: PinMetrics.legDirection, height: PinMetrics.legDirection)
        case .legLabel, .lightLabel:
            return CGSize(width: 0, height: PinMetrics.labelHeight)   // width comes from the text
        }
    }

    /// Space reserved around the body for strokes and halos (the selected ring and its 3 pt casing reach furthest).
    var padding: CGFloat { isSelected ? 6 : 4 }

    /// Height of the block the name takes, at the standard size: two lines of `caption2`, and a gap.
    static let nameBlock = CGSize(width: PinMetrics.nameMaxWidth, height: 28 + PinMetrics.nameGap)
    var hasName: Bool { isSelected && name?.isEmpty == false }

    /// For a cluster, the family it stands for ("result", "saved", "stop", "stopOtherDay"); empty for anything else.
    var clusterFamilyName: String {
        switch kind {
        case .cluster(let family, _, _): String(describing: family)
        case .stopCluster(_, let otherDay): otherDay ? "stopOtherDay" : "stop"
        default: ""
        }
    }

    /// The whole bitmap, in points at the standard size bucket; nil for the labels, whose width the text decides.
    var canvas: CGSize? {
        if case .legLabel = kind { return nil }
        if case .lightLabel = kind { return nil }
        let body = bodySize
        let width = max(body.width, hasName ? Self.nameBlock.width : 0) + padding * 2
        let height = body.height + padding * 2 + (hasName ? Self.nameBlock.height : 0)
        return CGSize(width: width, height: height)
    }

    /// The transparent margin, at each side of the bitmap in points at the standard size, that a name narrower than its block leaves.
    /// The bitmap is as wide as the wider of the body and the 160 pt name block, and the padding round it. The ink is as wide as the
    /// wider of the body with its padding (the ring and the casing are drawn out to it) and the name as it is laid out (`PinArtwork.
    /// laidOutNameWidth`, 160 at most) with its halo. Zero without a name, and for a body that is wider than the name.
    func inkInset(nameWidth: CGFloat?) -> CGFloat {
        guard hasName, let nameWidth else { return 0 }
        let body = bodySize.width + 2 * padding
        let name = min(nameWidth, Self.nameBlock.width) + 2 * PinMetrics.nameHalo
        return max(0, (max(bodySize.width, Self.nameBlock.width) + 2 * padding - max(body, name)) / 2)
    }

    /// The point of the bitmap that sits on the coordinate: the tail's tip for a result, the centre of a circle. Nil where the
    /// canvas is unknown (labels sit centred on the coordinate).
    var anchor: CGPoint? {
        guard let canvas else { return nil }
        let top = padding + (hasName && nameAbove ? Self.nameBlock.height : 0)
        switch kind {
        case .result: return CGPoint(x: canvas.width / 2, y: top + bodySize.height)
        default: return CGPoint(x: canvas.width / 2, y: top + bodySize.height / 2)
        }
    }

    /// The reuse identifier of the annotation view that shows this content. Views are dequeued by it, so a pin never takes a
    /// view of another family.
    var reuseIdentifier: String {
        switch kind {
        case .result: "result"
        case .saved: "saved"
        case .dropped: "dropped"
        case .stop(_, _, let otherDay): otherDay ? "stop-dim" : "stop"
        case .cluster, .stopCluster: "cluster"
        case .legLabel: "leg-label"
        case .legDirection: "leg-direction"
        case .lightLabel: "light-label"
        }
    }

    static let allReuseIdentifiers = ["result", "saved", "dropped", "stop", "stop-dim", "cluster", "leg-label", "leg-direction",
                                       "light-label"]
}

/// The cache key: content and environment.
struct PinBitmapKey: Hashable, Sendable {
    var content: PinContent
    var environment: PinEnvironment
}
