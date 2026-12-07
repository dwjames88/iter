import CoreGraphics
import Foundation
import IterFeatures
import IterModel
import MapKit
import Testing
@testable import IterMap

/// The searched area, the light-direction lines and the weather imagery of DESIGN.md 3.4, and the standard set of extensions.
@MainActor
@Suite struct AreaLightImageryTests {
    typealias F = OverlayFixtures

    let ring = [Coordinate(latitude: 38.6, longitude: -109.6), Coordinate(latitude: 38.7, longitude: -109.5), Coordinate(latitude: 38.6, longitude: -109.4)]

    // MARK: Area

    @Test func eachRingIsACasingAndADashedEdgeWithNoFill() throws {
        let provider = AreaOverlayProvider()
        let specs = provider.overlaySpecs(for: F.context(MapLayers(areaOutline: [ring, ring])))
        #expect(Set(specs.map(\.id)) == ["area-casing:0", "area-casing:1", "area:0", "area:1"])
        let casing = try #require(provider.renderer(for: F.spec("area-casing:0", in: specs)!.make()) as? MKPolygonRenderer)
        let edge = try #require(provider.renderer(for: F.spec("area:0", in: specs)!.make()) as? MKPolygonRenderer)
        #expect(casing.lineWidth == 4 && casing.fillColor == nil && casing.lineDashPattern == nil)
        #expect(edge.lineWidth == 1.5 && edge.fillColor == nil && edge.lineDashPattern == [6, 4])
        #expect(F.spec("area-casing:0", in: specs)!.order < F.spec("area:0", in: specs)!.order)
    }

    @Test func aRingOfTwoPointsIsNotAnArea() {
        #expect(AreaOverlayProvider().overlaySpecs(for: F.context(MapLayers(areaOutline: [[ring[0], ring[1]]]))).isEmpty)
        #expect(AreaOverlayProvider().overlaySpecs(for: F.context(.empty)).isEmpty)
    }

    @Test func theAreaSitsUnderTheRoute() {
        let area = AreaOverlayProvider().overlaySpecs(for: F.context(MapLayers(areaOutline: [ring])))
        let route = RouteOverlayProvider().overlaySpecs(for: F.context(F.trip(legs: [F.leg("a", path: F.path(F.moab, F.windows))])))
        #expect(area.map(\.order).max()! < route.map(\.order).min()!)
    }

    @Test func theAreaIsDrawnInTheSchemeItWasMadeFor() throws {
        let provider = AreaOverlayProvider()
        func edgeColor(dark: Bool) throws -> PlatformColor {
            let specs = provider.overlaySpecs(for: F.context(MapLayers(areaOutline: [ring]), dark: dark))
            let r = try #require(provider.renderer(for: F.spec("area:0", in: specs)!.make()) as? MKPolygonRenderer)
            return try #require(r.strokeColor)
        }
        #expect(try edgeColor(dark: false) != edgeColor(dark: true))
        let l = AreaOverlayProvider().overlaySpecs(for: F.context(MapLayers(areaOutline: [ring])))
        let d = AreaOverlayProvider().overlaySpecs(for: F.context(MapLayers(areaOutline: [ring]), dark: true))
        #expect(l[0].revision != d[0].revision)
    }

    @Test func aPolygonTheProviderDidNotMakeIsNotItsToDraw() {
        var coordinates = ring.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
        #expect(AreaOverlayProvider().renderer(for: MKPolygon(coordinates: &coordinates, count: 3)) == nil)
    }

    // MARK: Light direction

    func lightLayers() -> MapLayers {
        let origin = Coordinate(latitude: 38.6, longitude: -109.5)
        return MapLayers(lightDirection: LightDirectionLayer(origin: origin, lines: [
            LightLine(kind: .sunrise, bearing: 119, labelText: "7:24 AM · 119° ESE"),
            LightLine(kind: .sunNow, bearing: 190, labelText: "now"),
            LightLine(kind: .moonrise, bearing: 98, labelText: "moon"),
            LightLine(kind: .milkyWayCore, bearing: 160, labelText: "core"),
        ]))
    }

    let region = GeoRegion(center: Coordinate(latitude: 38.6, longitude: -109.5), latitudeDelta: 0.3, longitudeDelta: 0.4)

    @Test func theLinesEndWhereTheirLabelsAreAndAskForTheSettledCamera() throws {
        let provider = LightLinesOverlayProvider()
        #expect(provider.dependsOnSettledCamera)
        let layers = lightLayers()
        let specs = provider.overlaySpecs(for: F.context(layers, region: region))
        let labels = AnnotationFlattener(layers: layers, selection: nil, visibleRegion: region).specs().filter { $0.id.hasPrefix("light-label:") }
        #expect(labels.count == 4)
        for label in labels {
            let kind = String(label.id.dropFirst("light-label:".count))
            let line = F.line(try #require(F.spec("light:\(kind)", in: specs)))
            let end = line.points.last!.coordinate
            #expect(abs(end.latitude - label.coordinate.latitude) < 1e-4 && abs(end.longitude - label.coordinate.longitude) < 1e-4, "\(kind)")
        }
        #expect(specs.allSatisfy { $0.level == .aboveLabels })
    }

    @Test func aLineRunsFortyTwoHundredthsOfTheShorterSide() {
        let specs = LightLinesOverlayProvider().overlaySpecs(for: F.context(lightLayers(), region: region))
        let line = F.line(F.spec("light:sunrise", in: specs)!)
        let start = Coordinate(latitude: line.points[0].coordinate.latitude, longitude: line.points[0].coordinate.longitude)
        let end = Coordinate(latitude: line.points.last!.coordinate.latitude, longitude: line.points.last!.coordinate.longitude)
        let shorter = min(0.3 * 111_195, 0.4 * 111_195 * cos(38.6 * .pi / 180))
        #expect(abs(start.distance(to: end) - shorter * 0.42) < 20)
    }

    @Test func theLinesHideOverThreeHundredKilometresAndBeforeTheCameraHasSettled() {
        let wide = GeoRegion(center: region.center, latitudeDelta: 4, longitudeDelta: 4)
        #expect(LightLinesOverlayProvider().overlaySpecs(for: F.context(lightLayers(), region: wide)).isEmpty)
        #expect(LightLinesOverlayProvider().overlaySpecs(for: F.context(lightLayers(), region: nil)).isEmpty)
        #expect(LightLinesOverlayProvider().overlaySpecs(for: F.context(.empty, region: region)).isEmpty)
    }

    @Test func eachKindHasItsOwnStyleFromTheTable() {
        let palette = OverlayPalette(environment: F.environment())
        let sunrise = LightLinesOverlayProvider.style(for: .sunrise, palette: palette)
        #expect(sunrise.line.width == 2.5 && sunrise.casing?.width == 5.5 && sunrise.line.dash.isEmpty && sunrise.line.color == palette.sun)
        let now = LightLinesOverlayProvider.style(for: .sunNow, palette: palette)
        #expect(now.line.width == 4 && now.line.endDot == 10)
        let moon = LightLinesOverlayProvider.style(for: .moonset, palette: palette)
        #expect(moon.line.width == 2 && moon.line.dash == [2, 5] && moon.casing == nil && moon.line.color == palette.moon)
        let core = LightLinesOverlayProvider.style(for: .milkyWayCore, palette: palette)
        #expect(core.line.width == 2 && core.line.dash == [1, 4] && core.line.roundCaps)
    }

    @Test func aChangedCameraPutsTheLinesBack() {
        let provider = LightLinesOverlayProvider()
        let a = provider.overlaySpecs(for: F.context(lightLayers(), region: region))
        let zoomed = GeoRegion(center: region.center, latitudeDelta: 0.1, longitudeDelta: 0.13)
        let b = provider.overlaySpecs(for: F.context(lightLayers(), region: zoomed))
        #expect(a.map(\.revision) != b.map(\.revision))
        #expect(a.map(\.revision) == provider.overlaySpecs(for: F.context(lightLayers(), region: region)).map(\.revision))
    }

    // MARK: Imagery

    @Test func imageryIsATileOverlayThatNeverReplacesTheMapAndDrawsAtItsAlpha() throws {
        let choice = ImageryChoice(id: "radar", name: "Radar", urlTemplate: "https://example.invalid/{z}/{x}/{y}.png", minimumZ: 2, maximumZ: 9, alpha: 0.6)
        let provider = ImageryOverlayProvider()
        let specs = provider.overlaySpecs(for: F.context(MapLayers(imagery: choice)))
        #expect(specs.count == 1 && specs[0].level == .aboveRoads && specs[0].order == 0)
        let overlay = try #require(specs[0].make() as? MKTileOverlay)
        #expect(!overlay.canReplaceMapContent && overlay.minimumZ == 2 && overlay.maximumZ == 9)
        let renderer = try #require(provider.renderer(for: overlay) as? MKTileOverlayRenderer)
        #expect(abs(renderer.alpha - 0.6) < 0.0001)
        #expect(provider.overlaySpecs(for: F.context(.empty)).isEmpty)
    }

    @Test func aNewTemplateOrAlphaIsANewRevision() {
        let a = ImageryChoice(id: "radar", name: "Radar", urlTemplate: "https://example.invalid/{z}/{x}/{y}.png", alpha: 0.6)
        var b = a
        b.alpha = 0.75
        var c = a
        c.urlTemplate = "https://example.invalid/other/{z}/{x}/{y}.png"
        let p = ImageryOverlayProvider()
        let ra = p.overlaySpecs(for: F.context(MapLayers(imagery: a)))[0].revision
        #expect(ra != p.overlaySpecs(for: F.context(MapLayers(imagery: b)))[0].revision)
        #expect(ra != p.overlaySpecs(for: F.context(MapLayers(imagery: c)))[0].revision)
    }

    @Test func aTileThatFailsIsAnEmptyTileNotAnError() async {
        let overlay = QuietTileOverlay(urlTemplate: "https://example.invalid/{z}/{x}/{y}.png")
        let outcome = await withCheckedContinuation { (continuation: CheckedContinuation<(Bool, Bool), Never>) in
            overlay.loadTile(at: MKTileOverlayPath(x: 0, y: 0, z: 0, contentScaleFactor: 1)) { data, error in
                continuation.resume(returning: (data == nil || data?.isEmpty == true, error == nil))
            }
        }
        #expect(outcome.0 && outcome.1)
    }

    // MARK: The standard set

    @Test func theStandardSetHasFourExtensionsWithDistinctIdentifiers() {
        let ids = IterMapStandard.extensions().map(\.identifier)
        #expect(ids.count == 4 && Set(ids).count == 4)
    }

    @Test func installingTheStandardSetTwiceRegistersEachProviderOnce() {
        let controller = MapController(session: MapSession(), showsUserLocation: false)
        for _ in 0..<3 { for e in IterMapStandard.extensions() { controller.install(e) } }
        #expect(controller.overlayProviders.count == 4)
    }

    @Test func allFourProvidersDrawTogetherAndEveryIdIsUnique() {
        let session = MapSession()
        let controller = MapController(session: session, showsUserLocation: false)
        for e in IterMapStandard.extensions() { controller.install(e) }
        var layers = F.trip(legs: [F.leg("a", path: F.path(F.moab, F.windows))])
        layers.areaOutline = [ring]
        layers.imagery = ImageryChoice(id: "radar", name: "Radar", urlTemplate: "https://example.invalid/{z}/{x}/{y}.png")
        layers.lightDirection = lightLayers().lightDirection
        session.layers = layers
        session.cameraSettled(CameraChange(region: region, heading: 0, byUser: false))
        controller.sync()
        let ids = controller.overlays.ids
        #expect(ids.contains("imagery:radar") && ids.contains("area:0") && ids.contains("route:a") && ids.contains("light:sunrise"))
        #expect(controller.mapView.overlays.count == ids.count)
    }
}
