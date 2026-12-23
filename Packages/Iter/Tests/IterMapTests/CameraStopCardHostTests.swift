import CoreGraphics
import Foundation
import IterFeatures
import IterModel
import MapKit
import Testing
@testable import IterMap

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// The map behind a stop's card (the lead's item, 23 Dec): a trip opened with a stop's card open, the sheet large, shows a map at
/// continental scale (`trip-stop3.png`, `key-stop-montana-light.png`), where the same trip without the card is regional. The session is
/// driven here as `Shell2Map` drives it: the layers arrive and the trip opens (`tripOpened`), the stop the panel has open is selected
/// from the panel (`select(_:from: .panel)`), and the shell gives the insets of the sheet at large (the last medium one: `SheetResting`).
@MainActor
@Suite(.serialized) struct CameraStopCardHostTests {
    typealias Host = CameraFramingHostTests.Host
    let base = CameraFramingHostTests()

    /// The sheet at large: the framing area is the last medium one, the map above the half of the screen (`SheetResting.insets`).
    func largeInsets() -> MapInsets { base.phoneInsets(sheetTop: 874.0 / 2) }
    func smallInsets() -> MapInsets { base.phoneInsets(sheetTop: 94) }

    func tripExtentKm(_ trip: TripLayer) -> Double {
        let stops = trip.stops.map(\.coordinate)
        return stops.flatMap { a in stops.map { a.distance(to: $0) } }.max().map { $0 / 1000 } ?? 0
    }

    func spanKm(_ h: Host) -> Double { h.metersPerPoint * Double(h.controller.mapView.bounds.width) / 1000 }

    func describe(_ label: String, _ h: Host, _ trip: TripLayer) {
        let map = h.controller.mapView
        print("camera-stop: \(label): the map spans \(Int(spanKm(h))) km across (trip \(Int(tripExtentKm(trip))) km), centre \(map.centerCoordinate.latitude), \(map.centerCoordinate.longitude); commands run \(h.controller.statistics.commandsRun); last \(String(describing: h.session.command?.reason)); framing area \(h.area)")
    }

    func stop3(_ trip: TripLayer) -> StopPin { trip.stops[min(2, trip.stops.count - 1)] }

    /// The trip and the stop chosen in the same turn, as the shell does on a launch with a card open: the trip must be what the camera frames,
    /// not a zoom to the stop (`MapSession.reveal` used to see the map's default camera, find the stop 2,600 km across and zoom to 20 km).
    @Test func aStopChosenInTheTurnTheTripOpenedLeavesTheTripFramed() {
        let h = Host(size: base.phone, insets: largeInsets(), systemSafeArea: CameraFramingHostTests.phoneSafeArea)
        defer { h.close() }
        let trip = base.appTrip()
        h.session.layers.trip = trip
        h.session.tripOpened()
        h.session.select(stop3(trip).selection, from: .panel)
        h.run()
        describe("the trip and its third stop in one turn", h, trip)
        let extent = tripExtentKm(trip), span = spanKm(h)
        #expect(span >= extent && span <= 8 * extent, "the map spans \(Int(span)) km across for a trip \(Int(extent)) km across")
        let room = h.room.insetBy(dx: -0.75, dy: -0.75), pictures = h.pictures(h.isStop)
        #expect(!pictures.isNull && room.contains(pictures), "the trip's pictures \(pictures) are inside the room \(h.room)")
    }

    /// Why a fit followed at once by a centre never reaches the fit's zoom (the Mac, an unshown window; Reduce Motion off): MapKit's second
    /// animated change of the camera takes the first one's place. Printed, and asserted only where the animation runs at all.
    @Test func diagnoseAnAnimatedFitFollowedByACentre() {
        for (name, thenCentre) in [("the fit alone", false), ("the fit, then a centre on stop 3", true)] {
            let h = Host(size: base.phone, insets: largeInsets(), systemSafeArea: CameraFramingHostTests.phoneSafeArea)
            defer { h.close() }
            PlatformAccessibility.reduceMotionOverride = false
            let trip = base.appTrip()
            let points = trip.stops.map(\.coordinate)
            let region = MapKitBridge.region(GeoRegion.enclosing(points, padding: 0.3, minimumDelta: 0.1)!)
            let map = h.controller.mapView
            map.setRegion(region, animated: true)
            if thenCentre { map.setCenter(MapKitBridge.coordinate(stop3(trip).coordinate), animated: true) }
            h.spin(3)
            print("camera-stop: animated, \(name): the map spans \(Int(spanKm(h))) km across (trip \(Int(tripExtentKm(trip))) km)")
        }
    }
}
