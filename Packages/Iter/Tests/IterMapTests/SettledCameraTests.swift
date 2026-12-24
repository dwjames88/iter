import CoreGraphics
import Foundation
import Testing
@testable import IterMap

/// R5-M2 without a map: what makes a settle one that no gesture made (`SettledCamera.isUnchanged`).
@Suite struct SettledCameraTests {
    let before = SettledCamera(viewMiddle: CGPoint(x: 52_000_000, y: 104_000_000), areaMiddle: CGPoint(x: 52_010_000, y: 103_990_000), pointsPerMapPoint: 0.002, heading: 0, pitch: 0)

    func later(_ edit: (inout SettledCamera) -> Void = { _ in }) -> SettledCamera {
        var c = before
        edit(&c)
        return c
    }

    /// Moves both middles by `points` along x and y, as a pan does.
    func panned(_ x: Double, _ y: Double) -> SettledCamera {
        later { c in
            for keyPath in [\SettledCamera.viewMiddle, \SettledCamera.areaMiddle] {
                c[keyPath: keyPath].x += x / c.pointsPerMapPoint
                c[keyPath: keyPath].y += y / c.pointsPerMapPoint
            }
        }
    }

    @Test func theMiddleTheScaleAndTheAnglesWhereTheyWereIsTheSameCamera() {
        #expect(before.isUnchanged(in: later()))
        // Float noise from reading the map's own projection twice is not a move: 0.4 pt of the middle, a hundredth of a percent of scale.
        #expect(before.isUnchanged(in: panned(0.4, 0)))
        #expect(before.isUnchanged(in: later { $0.pointsPerMapPoint *= 1 + 1e-5 }))
    }

    @Test func eitherMiddleWhereItWasIsTheSameCamera() {
        // macOS in the middle of a resize: bounds still has the old size, so the middle of the view reads 160 pt off; the visible area's did not move.
        #expect(before.isUnchanged(in: later { $0.viewMiddle.x -= 160 / $0.pointsPerMapPoint }))
        // iOS with the phone turned: the safe area changed, so the middle of the visible area moved 34 pt; the view's did not.
        #expect(before.isUnchanged(in: later { $0.areaMiddle.y += 34 / $0.pointsPerMapPoint }))
        // Both off is a pan.
        #expect(!before.isUnchanged(in: later { $0.viewMiddle.x -= 160 / $0.pointsPerMapPoint; $0.areaMiddle.y += 34 / $0.pointsPerMapPoint }))
    }

    @Test func aPanAPinchARotationOrATiltIsAChange() {
        #expect(!before.isUnchanged(in: panned(12, 0)), "dragged 12 pt right")
        #expect(!before.isUnchanged(in: panned(0, -30)), "dragged 30 pt down")
        #expect(!before.isUnchanged(in: later { $0.pointsPerMapPoint *= 1.02 }), "pinched 2 %")
        #expect(!before.isUnchanged(in: later { $0.heading = 3 }), "turned")
        #expect(!before.isUnchanged(in: later { $0.pitch = 20 }), "tilted")
    }

    @Test func aHeadingThatCrossesNorthIsTheSameHeading() {
        var turned = before
        turned.heading = 359.995
        var north = before
        north.heading = 0.003
        #expect(turned.isUnchanged(in: north), "359.995 and 0.003 are 0.008 degrees apart")
        north.heading = 0.02
        #expect(!turned.isUnchanged(in: north), "and 0.025 degrees apart are a rotation")
    }

    @Test func aCameraWithNoScaleIsNotCompared() {
        var unknown = before
        unknown.pointsPerMapPoint = 0
        #expect(!unknown.isUnchanged(in: later()))
        #expect(!before.isUnchanged(in: later { $0.pointsPerMapPoint = 0 }))
    }
}
