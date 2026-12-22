import CoreGraphics
import Foundation
import Testing
@testable import IterMap

/// R5-M2 without a map: what makes a settle one that no gesture made (`SettledCamera.isUnchanged`).
@Suite struct SettledCameraTests {
    let before = SettledCamera(middle: CGPoint(x: 52_000_000, y: 104_000_000), pointsPerMapPoint: 0.002, heading: 0, pitch: 0)

    func later(_ edit: (inout SettledCamera) -> Void = { _ in }) -> SettledCamera {
        var c = before
        edit(&c)
        return c
    }

    @Test func theMiddleTheScaleAndTheAnglesWhereTheyWereIsTheSameCamera() {
        #expect(before.isUnchanged(in: later()))
        // Float noise from reading the map's own projection twice is not a move: 0.4 pt of the middle, a hundredth of a percent of scale.
        #expect(before.isUnchanged(in: later { $0.middle.x += 0.4 / $0.pointsPerMapPoint }))
        #expect(before.isUnchanged(in: later { $0.pointsPerMapPoint *= 1 + 1e-5 }))
    }

    @Test func aPanAPinchARotationOrATiltIsAChange() {
        #expect(!before.isUnchanged(in: later { $0.middle.x += 12 / $0.pointsPerMapPoint }), "dragged 12 pt right")
        #expect(!before.isUnchanged(in: later { $0.middle.y -= 30 / $0.pointsPerMapPoint }), "dragged 30 pt down")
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
