import CoreGraphics
import Foundation
import IterModel
import Testing
@testable import IterFeatures

/// Rule 1 is the first launch of a window, not of every map view the window makes (REVIEW-5, S1): the iPad makes a new map view when its
/// size class changes, and that view asks again.
@MainActor
@Suite struct MapSessionFirstLaunchTests {
    static let moab = Coordinate(latitude: 38.5733, longitude: -109.5498)
    static let region = GeoRegion(center: moab, latitudeDelta: 0.391, longitudeDelta: 0.25)

    func laidOut() -> MapSession {
        let s = MapSession()
        s.viewportChanged(MapViewport(width: 400, height: 800))
        s.setInsets(MapInsets(mark: MapEdgeInsets(bottom: 104), framing: MapEdgeInsets(top: 60, leading: 16, bottom: 300, trailing: 70)))
        return s
    }

    @Test func theFirstLaunchFramesYourLocationOnce() {
        let s = laidOut()
        s.firstLaunch(storedRegion: nil, userLocation: Self.moab)
        let first = s.command
        #expect(first?.reason == .firstLaunch)
        s.firstLaunch(storedRegion: nil, userLocation: Self.moab)
        #expect(s.command == first, "asked again, the same camera and no new command")
    }

    @Test func aTripFramedThenTheMapViewMadeAgainLeavesTheCameraWhereItIs() {
        let s = laidOut()
        s.firstLaunch(storedRegion: nil, userLocation: Self.moab)
        let id = UUID()
        let a = StopPin(tripID: id, stopID: UUID(), coordinate: Self.moab, name: "A", number: 1, day: 0)
        let b = StopPin(tripID: id, stopID: UUID(), coordinate: Coordinate(latitude: 38.62, longitude: -109.52), name: "B", number: 2, day: 0)
        s.layers.trip = TripLayer(tripID: id, activeDay: 0, stops: [a, b], legs: [LegValue(id: "0", day: 0, path: [a.coordinate, b.coordinate], durationText: "9 min")])
        s.tripOpened()
        let framed = s.command
        #expect(framed?.reason == .tripOpened)
        s.firstLaunch(storedRegion: nil, userLocation: Self.moab)   // the new map view's task
        #expect(s.command == framed && s.command?.reason == .tripOpened, "the camera does not jump back to your location")
    }

    @Test func aFirstLaunchAskedBeforeTheMapCanRunItStillRunsOnceItCan() {
        let s = MapSession()
        s.firstLaunch(storedRegion: nil, userLocation: Self.moab)   // the map has no size yet: held
        #expect(s.command == nil)
        s.viewportChanged(MapViewport(width: 400, height: 800))
        s.setInsets(MapInsets(mark: .zero, framing: MapEdgeInsets(top: 60, leading: 16, bottom: 300, trailing: 70)))
        #expect(s.command?.reason == .firstLaunch)
    }
}
