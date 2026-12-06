import Foundation
import IterFeatures
import IterModel
import MapKit
import Testing
@testable import IterMap

/// The overlay diff by id, and the stacking order of DESIGN.md 3.4 after any update.
@MainActor
@Suite struct OverlayRegistryTests {
    func spec(_ id: String, order: Int, revision: Int = 0, level: MKOverlayLevel = .aboveRoads) -> MapOverlaySpec {
        MapOverlaySpec(id: id, level: level, order: order, revision: revision) {
            MKPolyline(coordinates: [CLLocationCoordinate2D(latitude: 38, longitude: -109), CLLocationCoordinate2D(latitude: 38.1, longitude: -109.1)], count: 2)
        }
    }

    func order(_ map: MKMapView, _ registry: OverlayRegistry, level: MKOverlayLevel = .aboveRoads) -> [String] {
        map.overlays(in: level).compactMap { registry.ownerID(of: $0) }
    }

    @Test func addsAndRemovesById() {
        let map = MKMapView(frame: .zero)
        let registry = OverlayRegistry()
        var changes = registry.apply([spec("a", order: 0), spec("b", order: 1)], to: map)
        #expect(changes.added.sorted() == ["a", "b"] && changes.removed.isEmpty)
        #expect(order(map, registry) == ["a", "b"])
        changes = registry.apply([spec("b", order: 1)], to: map)
        #expect(changes.removed == ["a"] && changes.added.isEmpty)
        #expect(map.overlays.count == 1)
    }

    @Test func anUnchangedRevisionTouchesNothing() {
        let map = MKMapView(frame: .zero)
        let registry = OverlayRegistry()
        registry.apply([spec("a", order: 0, revision: 1), spec("b", order: 1, revision: 1)], to: map)
        let before = map.overlays.map { ObjectIdentifier($0 as AnyObject) }
        let changes = registry.apply([spec("a", order: 0, revision: 1), spec("b", order: 1, revision: 1)], to: map)
        #expect(changes.isEmpty)
        #expect(map.overlays.map { ObjectIdentifier($0 as AnyObject) } == before)
    }

    @Test func changingTheTopOverlayTouchesOnlyIt() {
        let map = MKMapView(frame: .zero)
        let registry = OverlayRegistry()
        registry.apply([spec("area", order: 1), spec("route", order: 2)], to: map)
        let changes = registry.apply([spec("area", order: 1), spec("route", order: 2, revision: 1)], to: map)
        #expect(changes.removed == ["route"] && changes.added == ["route"])
        #expect(order(map, registry) == ["area", "route"])
    }

    @Test func changingALowerOverlayRebuildsThoseAboveItSoTheStackingHolds() {
        let map = MKMapView(frame: .zero)
        let registry = OverlayRegistry()
        registry.apply([spec("imagery", order: 0), spec("area", order: 1), spec("route", order: 2)], to: map)
        let changes = registry.apply([spec("imagery", order: 0), spec("area", order: 1, revision: 1), spec("route", order: 2)], to: map)
        #expect(Set(changes.removed) == ["area", "route"] && Set(changes.added) == ["area", "route"])
        #expect(order(map, registry) == ["imagery", "area", "route"])
    }

    @Test func levelsAreIndependent() {
        let map = MKMapView(frame: .zero)
        let registry = OverlayRegistry()
        registry.apply([spec("route", order: 2), spec("light", order: 0, level: .aboveLabels)], to: map)
        let changes = registry.apply([spec("route", order: 2, revision: 1), spec("light", order: 0, level: .aboveLabels)], to: map)
        #expect(changes.removed == ["route"])
        #expect(registry.ids == ["route", "light"])
        #expect(map.overlays(in: .aboveLabels).count == 1)
    }

    @Test func aNewOverlayInTheMiddleOfTheOrderGoesInThere() {
        let map = MKMapView(frame: .zero)
        let registry = OverlayRegistry()
        registry.apply([spec("a", order: 0), spec("c", order: 2)], to: map)
        registry.apply([spec("a", order: 0), spec("b", order: 1), spec("c", order: 2)], to: map)
        #expect(order(map, registry) == ["a", "b", "c"])
    }
}
