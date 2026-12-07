import CoreGraphics
import Foundation
import IterModel
import MapKit
import Testing
@testable import IterMap

/// Two legs of one day never share a line (DESIGN.md 3.2), and the line is offset in screen points.
@MainActor
@Suite struct LegGeometryTests {
    typealias F = OverlayFixtures

    let out = F.path(F.moab, F.arch, n: 30)

    @Test func anOutAndBackOnTheSameRoadOffsetsTheLaterLegFivePoints() {
        let legs = [F.leg("out", path: out), F.leg("back", path: Array(out.reversed()))]
        #expect(LegCoincidence.offsets(for: legs) == ["back": 5])
    }

    @Test func aRoadTravelledAgainWithSlightlyDifferentVerticesIsStillTheSameRoad() {
        let shifted = out.enumerated().map { i, c in
            Coordinate(latitude: c.latitude + (i % 2 == 0 ? 0.00008 : -0.00008), longitude: c.longitude + 0.00005)
        }
        #expect(LegCoincidence.offsets(for: [F.leg("a", path: out), F.leg("b", path: shifted.reversed())])["b"] == 5)
    }

    @Test func aReturnThatRunsPartlyAlongEachOfTwoEarlierLegsIsOffsetOnce() {
        let a = F.path(F.moab, F.windows), b = F.path(F.windows, F.arch)
        let back = Array(b.reversed()) + Array(a.reversed())
        let offsets = LegCoincidence.offsets(for: [F.leg("a", path: a), F.leg("b", path: b), F.leg("back", path: back)])
        #expect(offsets == ["back": 5])
    }

    @Test func threeTripsAlongOneRoadAreFiveAndTenPointsOut() {
        let legs = [F.leg("1", path: out), F.leg("2", path: Array(out.reversed())), F.leg("3", path: out)]
        #expect(LegCoincidence.offsets(for: legs) == ["2": 5, "3": 10])
    }

    @Test func legsThatShareNothingAreNotMoved() {
        let elsewhere = F.path((38.2, -109.8), (38.3, -109.7))
        #expect(LegCoincidence.offsets(for: [F.leg("a", path: out), F.leg("b", path: elsewhere)]).isEmpty)
    }

    @Test func aLegThatOnlyCrossesAnotherIsNotMoved() {
        let crossing = F.path((38.60, -109.60), (38.70, -109.45))
        #expect(LegCoincidence.offsets(for: [F.leg("a", path: out), F.leg("b", path: crossing)]).isEmpty)
    }

    @Test func legsOfDifferentDaysDoNotCount() {
        let legs = [F.leg("a", day: 0, path: out), F.leg("b", day: 1, path: Array(out.reversed()))]
        #expect(LegCoincidence.offsets(for: legs).isEmpty)
    }

    @Test func theOffsetIsToTheRightOfTheDirectionOfTravel() {
        // Y grows southward: going east, the right-hand side is south (+y); going north (y falls), it is east (+x).
        let east = LineRenderer.offsetPoints([MKMapPoint(x: 0, y: 0), MKMapPoint(x: 100, y: 0), MKMapPoint(x: 200, y: 0)], by: 5)
        #expect(east.map(\.y) == [5, 5, 5] && east.map(\.x) == [0, 100, 200])
        let north = LineRenderer.offsetPoints([MKMapPoint(x: 0, y: 200), MKMapPoint(x: 0, y: 100), MKMapPoint(x: 0, y: 0)], by: 5)
        #expect(north.map(\.x) == [5, 5, 5])
        // The same road driven the other way ends up on the other side of it.
        let west = LineRenderer.offsetPoints([MKMapPoint(x: 200, y: 0), MKMapPoint(x: 0, y: 0)], by: 5)
        #expect(west.map(\.y) == [-5, -5])
    }

    @Test func aBendDoesNotTearTheOffsetLine() {
        let bent = LineRenderer.offsetPoints([MKMapPoint(x: 0, y: 0), MKMapPoint(x: 100, y: 0), MKMapPoint(x: 100, y: 100)], by: 10)
        // The corner moves along the bisector, so both of its segments stay 10 from the original.
        #expect(abs(bent[1].x - 90) < 0.001 && abs(bent[1].y - 10) < 0.001)
        let sharp = LineRenderer.offsetPoints([MKMapPoint(x: 0, y: 0), MKMapPoint(x: 100, y: 0), MKMapPoint(x: 0, y: 1)], by: 10)
        #expect(hypot(sharp[1].x - 100, sharp[1].y) <= 20.001, "the miter is kept from running away")
    }

    @Test func aTileThatDoesNotMeetTheLineGetsNoPath() {
        let points = [MKMapPoint(x: 1000, y: 1000), MKMapPoint(x: 2000, y: 1000)]
        let away = MKMapRect(x: 50_000, y: 50_000, width: 100, height: 100)
        #expect(LineRenderer.path(points: points, offset: 0, visible: away, convert: { CGPoint(x: $0.x, y: $0.y) }).isEmpty)
        let on = MKMapRect(x: 1200, y: 900, width: 100, height: 200)
        #expect(!LineRenderer.path(points: points, offset: 0, visible: on, convert: { CGPoint(x: $0.x, y: $0.y) }).isEmpty)
    }

    @Test func theBoundingBoxIsWiderThanThePointsSoAnEndOfTheLineIsNotClipped() {
        let line = LineOverlay(owner: "route", coordinates: F.path(F.moab, F.windows), style: LineStyle(width: 4, color: OverlayPalette(environment: F.environment()).routeActive))
        var tight = MKMapRect.null
        for p in line.points { tight = tight.union(MKMapRect(origin: p, size: MKMapSize(width: 0, height: 0))) }
        #expect(line.boundingMapRect.contains(tight))
        #expect(line.boundingMapRect.width > tight.width + 2000)
    }
}
