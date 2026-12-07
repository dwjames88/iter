import CoreGraphics
import Foundation
import IterFeatures
import IterModel
import MapKit
import Testing
@testable import IterMap

/// The route of DESIGN.md 3.4: a casing under the active day's legs, the other days thin, estimated legs dashed, the driven part of
/// a leg in the inactive colour, and the stacking that goes with it.
@MainActor
@Suite struct RouteOverlayTests {
    typealias F = OverlayFixtures

    let a = F.path(F.moab, F.windows)
    let b = F.path(F.windows, F.arch)

    func specs(_ layers: MapLayers, dark: Bool = false, contrast: Bool = false) -> [MapOverlaySpec] {
        RouteOverlayProvider().overlaySpecs(for: F.context(layers, dark: dark, contrast: contrast))
    }

    @Test func anActiveLegHasACasingUnderItsLine() {
        let layers = F.trip(legs: [F.leg("a", path: a)])
        let all = specs(layers)
        let casing = F.spec("route-casing:a", in: all)!, line = F.spec("route:a", in: all)!
        #expect(casing.order < line.order)
        let palette = OverlayPalette(environment: F.environment())
        let c = F.line(casing).style, l = F.line(line).style
        #expect(c.width == 7 && c.color == palette.casing && c.dash.isEmpty)
        #expect(l.width == 4 && l.color == palette.routeActive && l.dash.isEmpty)
        #expect(all.allSatisfy { $0.level == .aboveRoads })
    }

    @Test func anotherDaysLegIsThinQuietAndUncased() {
        let layers = F.trip(legs: [F.leg("a", path: a), F.leg("x", day: 1, path: b)])
        let all = specs(layers)
        #expect(F.spec("route-casing:x", in: all) == nil)
        let other = F.spec("route:x", in: all)!
        let style = F.line(other).style
        #expect(style.width == 3 && style.color == OverlayPalette(environment: F.environment()).routeInactive)
        // Under the active day's casing, so a grey line never cuts a stripe through the active one.
        #expect(other.order < F.spec("route-casing:a", in: all)!.order)
    }

    @Test func theSelectedLegIsFiveWideWithItsCasingAndOnTop() {
        let layers = F.trip(legs: [F.leg("a", path: a), F.leg("b", path: b)], selected: "b")
        let all = specs(layers)
        let selected = F.line(F.spec("route:b", in: all)!).style, plain = F.line(F.spec("route:a", in: all)!).style
        #expect(selected.width == 5 && plain.width == 4)
        #expect(F.line(F.spec("route-casing:b", in: all)!).style.width == 8)
        #expect(F.spec("route:b", in: all)!.order > F.spec("route:a", in: all)!.order)
    }

    @Test func anEstimatedLegIsDashedFourThreeAndItsCasingIsNot() {
        let layers = F.trip(legs: [F.leg("e", path: [Coordinate(latitude: 38.5, longitude: -109.5), Coordinate(latitude: 38.4, longitude: -109.4)], estimated: true)])
        let all = specs(layers)
        let line = F.line(F.spec("route:e", in: all)!).style
        #expect(line.dash == [4, 3] && line.width == 4)
        #expect(F.line(F.spec("route-casing:e", in: all)!).style.dash.isEmpty)
    }

    @Test func aLegWithoutAPathDrawsNothing() {
        #expect(specs(F.trip(legs: [F.leg("none", path: [])])).isEmpty)
    }

    @Test func noActiveDayMeansEveryLegIsActive() {
        let all = specs(F.trip(legs: [F.leg("a", path: a), F.leg("x", day: 3, path: b)], activeDay: nil))
        #expect(F.spec("route-casing:a", in: all) != nil && F.spec("route-casing:x", in: all) != nil)
    }

    @Test func goDrawsTheDrivenPartInTheInactiveColourOverTheRoute() {
        var layers = F.trip(legs: [F.leg("a", path: a)])
        layers.go = GoLayer(drivenPath: Array(a[0...5]), remainingPath: Array(a[5...]))
        let all = specs(layers)
        let driven = F.spec("go-driven", in: all)!, remaining = F.spec("go-remaining", in: all)!
        let palette = OverlayPalette(environment: F.environment())
        #expect(F.line(driven).style.color == palette.routeInactive)
        #expect(F.line(remaining).style.color == palette.routeActive)
        #expect(driven.order > F.spec("route:a", in: all)!.order)
        #expect(F.spec("go-driven-casing", in: all)!.order < driven.order)
    }

    @Test func aRevisionChangesOnlyForTheLegWhoseDrawingChanged() {
        let legs = [F.leg("a", path: a), F.leg("b", path: b)]
        let before = Dictionary(uniqueKeysWithValues: specs(F.trip(legs: legs)).map { ($0.id, $0.revision) })
        let after = Dictionary(uniqueKeysWithValues: specs(F.trip(legs: legs, selected: "b")).map { ($0.id, $0.revision) })
        let changed = Set(before.keys.filter { before[$0] != after[$0] })
        #expect(changed == ["route:b", "route-casing:b"])
        #expect(before["route:a"] == after["route:a"])
    }

    @Test func theSameInputsGiveTheSameRevisions() {
        let layers = F.trip(legs: [F.leg("a", path: a)])
        #expect(specs(layers).map(\.revision) == specs(layers).map(\.revision))
    }

    @Test func aChangeOfSchemeOrContrastChangesEveryRevisionSoTheColoursAreResolvedAgain() {
        let layers = F.trip(legs: [F.leg("a", path: a)])
        let light = specs(layers), dark = specs(layers, dark: true), hc = specs(layers, contrast: true)
        for i in light.indices {
            #expect(light[i].revision != dark[i].revision)
            #expect(light[i].revision != hc[i].revision)
        }
        let routeLight = F.line(F.spec("route:a", in: light)!).style.color, routeHC = F.line(F.spec("route:a", in: hc)!).style.color
        #expect(routeLight != routeHC)   // route/activeHC
    }

    @Test func anEditedPathChangesTheRevision() {
        var moved = a
        moved[3] = Coordinate(latitude: moved[3].latitude + 0.001, longitude: moved[3].longitude)
        let r1 = F.spec("route:a", in: specs(F.trip(legs: [F.leg("a", path: a)])))!.revision
        let r2 = F.spec("route:a", in: specs(F.trip(legs: [F.leg("a", path: moved)])))!.revision
        #expect(r1 != r2)
    }

    @Test func theProviderClaimsItsOwnLinesOnlyAndMakesALineRenderer() {
        let provider = RouteOverlayProvider()
        let spec = provider.overlaySpecs(for: F.context(F.trip(legs: [F.leg("a", path: a)]))).first!
        let overlay = spec.make()
        #expect(provider.renderer(for: overlay) is LineRenderer)
        #expect(provider.renderer(for: MKPolyline(coordinates: [CLLocationCoordinate2D(latitude: 38, longitude: -109), CLLocationCoordinate2D(latitude: 38.1, longitude: -109)], count: 2)) == nil)
        // A light line is not the route's.
        let light = LineOverlay(owner: "light", coordinates: a, style: LineStyle(width: 2, color: OverlayPalette(environment: F.environment()).sun))
        #expect(provider.renderer(for: light) == nil)
    }

    @Test func theRouteGoesThroughTheControllerAndTheRegistryAndStaysAsStacked() {
        let session = MapSession()
        let controller = MapController(session: session, showsUserLocation: false)
        for e in IterMapStandard.extensions() { controller.install(e) }
        session.layers = F.trip(legs: [F.leg("a", path: a), F.leg("x", day: 1, path: b)], selected: nil)
        controller.sync()
        #expect(controller.overlays.ids == ["route-casing:a", "route:a", "route:x"])
        let order = controller.mapView.overlays(in: .aboveRoads).compactMap { controller.overlays.ownerID(of: $0) }
        #expect(order == ["route:x", "route-casing:a", "route:a"])
        // Selecting the leg puts back the legs above it only; the thin one underneath is untouched.
        let before = controller.overlays.overlay(forID: "route:x")
        session.layers.trip?.selectedLegID = "a"
        controller.sync()
        #expect(controller.overlays.overlay(forID: "route:x") === before)
        #expect(controller.overlays.ids.contains("route-casing:a"))
    }
}
