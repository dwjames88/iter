import CoreGraphics
import Foundation
import IterModel
import Testing
@testable import IterFeatures

/// A search is framed by its identity, not by what its results hold (DESIGN "Changes after the camera was fixed", "Not to ship as built" 2;
/// MAP-PERF.md, "Open"). The shells give `searchSubmitted` the search the results belong to (`FindModel.searchIdentity`): another query is
/// framed after the user has moved the map even when its results contain every result of the last one, and the same query's results
/// arriving again, or late, are not framed again.
@MainActor
@Suite struct MapSessionSearchIdentityTests {
    static let moab = Coordinate(latitude: 38.5733, longitude: -109.5498)
    static let region = GeoRegion(center: moab, latitudeDelta: 0.391, longitudeDelta: 0.25)
    static let viewport = MapViewport(width: 400, height: 800)
    static let framing = MapEdgeInsets(top: 60, leading: 16, bottom: 300, trailing: 70)

    func searching() -> MapSession {
        let s = MapSession()
        s.viewportChanged(Self.viewport)
        s.setInsets(MapInsets(mark: MapEdgeInsets(bottom: 104), framing: Self.framing))
        s.cameraSettled(CameraChange(region: Self.region, heading: 0, byUser: false))
        s.framingSettleInterval = .milliseconds(30)
        return s
    }

    func at(_ x: Double, _ y: Double) -> Coordinate {
        MapProjection(region: Self.region, viewport: Self.viewport).coordinate(at: CGPoint(x: x, y: y))
    }

    func deliver(_ s: MapSession, _ coordinates: [Coordinate], search: Int) {
        s.layers.results = coordinates.enumerated().map { ResultPin(placeID: UUID(), coordinate: $1, name: "P", rank: $0 + 1, score: 50, window: .goldenEvening) }
        s.searchSubmitted(search: search)
    }

    func pictures(_ command: CameraCommand?) -> [Coordinate] {
        if case .fit(let fit)? = command?.action { fit.pictures } else { [] }
    }

    func gesture(_ s: MapSession) { s.cameraSettled(CameraChange(region: Self.region, heading: 0, byUser: true)) }

    @Test func aNewQueryWhoseResultsContainTheWholePreviousSetIsFramedAfterAGesture() async throws {
        let s = searching()
        let a = at(100, 200), b = at(200, 300), c = at(250, 100)
        deliver(s, [a, b], search: 1)
        await s.framingSettled()
        let first = try #require(s.command)
        #expect(pictures(first) == [a, b])
        gesture(s)
        deliver(s, [a, b, c], search: 2)   // another query, whose results hold both of the last one's
        await s.framingSettled()
        #expect(s.command?.serial == first.serial + 1 && s.command?.reason == .searchSubmitted, "it is framed")
        #expect(Set(pictures(s.command)) == Set([a, b, c]), "and it frames all of its results")
    }

    @Test func aNewQueryWithExactlyTheLastResultsIsFramedAfterAGestureToo() async throws {
        let s = searching()
        let a = at(100, 200), b = at(200, 300)
        deliver(s, [a, b], search: 1)
        await s.framingSettled()
        let first = try #require(s.command)
        gesture(s)
        deliver(s, [a, b], search: 2)   // the same words typed again: a new run with the same places
        await s.framingSettled()
        #expect(s.command?.serial == first.serial + 1 && Set(pictures(s.command)) == Set([a, b]))
    }

    @Test func theSameQueryDeliveringItsResultsAgainIsNotFramedAgain() async throws {
        let s = searching()
        let a = at(100, 200), b = at(200, 300), c = at(250, 100)
        deliver(s, [a, b], search: 7)
        await s.framingSettled()
        let first = try #require(s.command)
        gesture(s)
        deliver(s, [a, b], search: 7)      // the same results again (a return to the list)
        await s.framingSettled()
        #expect(s.command == first, "the map is where the user put it")
        deliver(s, [a, b, c], search: 7)   // and a late result of the same query
        await s.framingSettled()
        #expect(s.command == first, "a late result adds to what was framed and moves nothing")
    }

    @Test func theSameQueryNarrowedByAFilterIsFramedAgain() async throws {
        let s = searching()
        let a = at(100, 200), b = at(200, 300)
        deliver(s, [a, b], search: 3)
        await s.framingSettled()
        let first = try #require(s.command)
        gesture(s)
        deliver(s, [a], search: 3)   // the same search, fewer results: not a late result
        await s.framingSettled()
        #expect(s.command?.serial == first.serial + 1 && pictures(s.command) == [a])
    }

    @Test func whileTheFramingHoldsTheSameResultsSendNothingWhateverTheSearch() async throws {
        let s = searching()
        let a = at(100, 200), b = at(200, 300)
        deliver(s, [a, b], search: 1)
        await s.framingSettled()
        let first = try #require(s.command)
        deliver(s, [a, b], search: 2)   // the camera is already where the framing put it
        await s.framingSettled()
        #expect(s.command == first)
        gesture(s)
        deliver(s, [a, b], search: 2)   // and the identity was kept: the same query again is still the same query
        await s.framingSettled()
        #expect(s.command == first)
    }
}
