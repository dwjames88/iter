import CoreGraphics
import Foundation

/// The sizes of DESIGN.md 3.2 and wireframe 13, in points at the standard size bucket.
enum PinMetrics {
    static let largeBucketFactor: CGFloat = 1.25

    // Result pin: a plate with a tail whose tip is the coordinate. The plate is the compact chip's size, its score column as wide as
    // "100" (DESIGN.md 3.2): 64 wide, where the earlier 52 could not hold a score of 100.
    static let resultPlate = CGSize(width: 64, height: 28)
    static let resultCorner: CGFloat = 9
    static let tail = CGSize(width: 12, height: 6)
    static let selectedPlateHeight: CGFloat = 32
    static let selectedPlateWidth12h: CGFloat = 128
    static let selectedPlateWidth24h: CGFloat = 106
    static let badge: CGFloat = 13

    // Circles.
    static let circle: CGFloat = 28
    static let circleSelected: CGFloat = 36
    static let clusterCapsule = CGSize(width: 58, height: 28)
    static let clusterCircle: CGFloat = 32
    static let clusterDot: CGFloat = 16
    /// A cluster of trip stops: 32 high and as wide as its numbers and symbols (`StopClusterLabel.capsuleWidth`: the one function that
    /// says how wide), with this padding at each end and this gap between the numbers and each symbol.
    static let stopClusterHeight: CGFloat = 32
    static let stopClusterPadding: CGFloat = 10
    static let stopClusterGap: CGFloat = 4
    static let legDirection: CGFloat = 20
    static let labelHeight: CGFloat = 22

    // Strokes.
    static let hairline: CGFloat = 0.75
    static let halo: CGFloat = 1
    static let selectedRing: CGFloat = 1.5
    static let selectedHalo: CGFloat = 3
    static let clusterOutline: CGFloat = 1.25
    static let lowConfidenceDash: [CGFloat] = [3, 2]

    // The name under (or over) a selected pin.
    static let nameMaxWidth: CGFloat = 160
    static let nameGap: CGFloat = 3
    /// How far the name's halo (a 1 pt shadow in the casing colour, three times over) reaches beyond its glyphs, at each side.
    static let nameHalo: CGFloat = 1

    /// iOS touch targets are at least this on both sides (the bitmap sits in the middle). Mac never goes under `macMinimum`.
    static let touchTarget: CGFloat = 44
    static let macMinimum: CGFloat = 28
}
