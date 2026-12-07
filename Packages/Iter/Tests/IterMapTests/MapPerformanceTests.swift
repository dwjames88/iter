import CoreGraphics
import Foundation
import IterFeatures
import IterModel
import MapKit
import QuartzCore
import Testing
@testable import IterMap

/// What can be measured inside IterMap's own files now. Every figure is printed with what it is (`map-measure:`); none of them is
/// the pan gate, which `scripts/bench-pins.sh` measures through the shells. They are numbers from a test build (debug unless run with `swift test -c release -Xswiftc -enable-testing`) on this Mac
/// (or the iOS simulator) with an `MKMapView` that is not in a window, so they show cost and shape, not device frame times.
@MainActor
@Suite struct MapPerformanceTests {
    func make() -> (MapSession, MapController) {
        let session = MapSession()
        let controller = MapController(session: session, showsUserLocation: false)
        controller.mapView.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        return (session, controller)
    }

    func ms(_ body: () -> Void) -> Double {
        let t = CACurrentMediaTime()
        body()
        return (CACurrentMediaTime() - t) * 1000
    }

    /// P8: "handing 2,000 pins to the map: at most 150 ms of main-thread time, once" (Release, a device). Here: flatten, diff and
    /// `addAnnotations` for 2,000 result pins, in this build.
    @Test func measureHandingTwoThousandPinsToTheMap() {
        let (session, c) = make()
        let pins = Fixtures.results(2000)
        let total = ms {
            session.layers.results = pins
            c.sync()
        }
        let apply = c.statistics.lastApplyMilliseconds
        print("map-measure: P8 hand 2,000 result pins to the map (flatten + diff + apply; \(BuildKind.name) test build, MKMapView not in a window): total \(String(format: "%.1f", total)) ms, of which annotation apply \(String(format: "%.1f", apply)) ms; budget 150 ms is Release on a device")
        #expect(c.mapView.annotations.count == 2000)
        #expect(c.statistics.annotationsAdded == 2000)
        #expect(total < 3000)       // a guard against something pathological, not the budget
    }

    /// "An update touches only what changed": at 2,000 pins, one score arriving, a no-op pass, and a re-ranked set.
    @Test func measureAnUpdateAtTwoThousandPins() {
        let (session, c) = make()
        session.layers.results = Fixtures.results(2000)
        c.sync()

        let one = ms {
            session.layers.results[1500].score = 3
            c.sync()
        }
        let oneStats = c.statistics
        let none = ms { c.sync() }
        let twenty = ms {
            for i in 0..<20 { session.layers.results[i * 90].score = 99 }
            c.sync()
        }
        print("map-measure: update at 2,000 pins (\(BuildKind.name) test build): one score \(String(format: "%.2f", one)) ms; nothing changed \(String(format: "%.2f", none)) ms; twenty scores \(String(format: "%.2f", twenty)) ms")
        #expect(oneStats.annotationsUpdated == 1)
        #expect(c.statistics.annotationsUpdated == 21)
        #expect(c.statistics.annotationsAdded == 2000 && c.statistics.annotationsRemoved == 0)
    }

    /// The flatten and diff alone (no map), the part that is pure Swift.
    @Test func measureTheDiffOfTwoThousandSpecs() {
        let layers = MapLayers(results: Fixtures.results(2000))
        var specs: [AnnotationSpec] = []
        let flatten = ms { specs = AnnotationFlattener(layers: layers, selection: nil, visibleRegion: nil).specs() }
        let old = Dictionary(uniqueKeysWithValues: specs.map { ($0.id, $0) })
        var changes = AnnotationChanges()
        let same = ms { changes = AnnotationDiff.changes(from: old, to: specs) }
        print("map-measure: flatten 2,000 results \(String(format: "%.2f", flatten)) ms; diff against itself \(String(format: "%.2f", same)) ms (\(BuildKind.name))")
        #expect(changes.isEmpty)
    }

    /// The pin images a 2,000-result set needs: how many distinct looks it has, and the cache holds them all.
    @Test func twoThousandResultsNeedFewDistinctImages() {
        let layers = MapLayers(results: Fixtures.results(2000))
        let specs = AnnotationFlattener(layers: layers, selection: nil, visibleRegion: nil).specs()
        let distinct = Set(specs.map(\.content)).count
        print("map-measure: 2,000 result pins are \(distinct) distinct images (cache limit \(PinBitmapCache.defaultLimit))")
        #expect(distinct <= PinBitmapCache.defaultLimit)
    }
}
