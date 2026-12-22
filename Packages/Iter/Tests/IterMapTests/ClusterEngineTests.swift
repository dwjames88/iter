import CoreGraphics
import Foundation
import IterFeatures
import IterModel
import MapKit
import Testing
@testable import IterMap

/// What the map is handed for a camera (DESIGN.md 3.3 point 6): at most 250 annotations, the rules of 3.3 kept, nothing regrouping
/// while the map slides, and the work done once per zoom bucket.
@MainActor
@Suite struct ClusterEngineTests {
    /// 2,000 results over a field four screens wide, the way the probe scatters them.
    func field(_ n: Int = 2000, width: Double = 4000, height: Double = 3000) -> [AnnotationSpec] {
        Camera.specs(MapLayers(results: Camera.results(Camera.scatter(n, width: width, height: height))))
    }

    func engine(_ specs: [AnnotationSpec]) -> ClusterEngine {
        let e = ClusterEngine()
        e.setPlaces(specs, sizeFactor: 1)
        return e
    }

    /// The places a handed set stands for: itself, or the members of a cluster.
    func covered(_ handed: [AnnotationSpec]) -> Set<String> {
        var out = Set<String>()
        for s in handed { if let members = s.clusterMembers { out.formUnion(members) } else { out.insert(s.id) } }
        return out
    }

    func inView(_ specs: [AnnotationSpec], _ camera: ClusterEngine.Camera) -> Set<String> {
        Set(specs.filter { camera.visible.contains(MKMapPoint(MapKitBridge.coordinate($0.coordinate))) }.map(\.id))
    }

    // MARK: How many, and what

    @Test func atMostTwoHundredAndFiftyAnnotationsAreHandedAndEveryPlaceInViewIsCovered() {
        for n in [2_000, 10_000] {
            let specs = field(n, width: 6000, height: 4000)
            let e = engine(specs)
            for camera in [Camera.camera(), Camera.camera(dx: 1500, dy: -700), Camera.camera(zoom: -8), Camera.camera(zoom: 8)] {
                let handed = e.handOver(camera)
                #expect(handed.count <= ClusterEngine.maximumHanded, "\(n) places: \(handed.count) handed")
                #expect(inView(specs, camera).isSubset(of: covered(handed)), "a place in view is neither shown nor in a cluster shown")
            }
        }
    }

    @Test func aVeryDenseViewIsCoarsenedToFitNotDropped() {
        let specs = field(10_000, width: 2560, height: 1600)
        let e = engine(specs)
        let camera = Camera.camera(width: 2560, height: 1600)
        let handed = e.handOver(camera)
        #expect(handed.count <= ClusterEngine.maximumHanded)
        #expect(e.statistics.coarsened > 0)
        // Every place in view is shown or in a cluster that is: even a big cluster near the edge is drawn from a seed the window holds.
        let missing = inView(specs, camera).subtracting(covered(handed)).count
        #expect(missing == 0, "\(missing) of the places in view are in a cluster that was not handed over")
    }

    @Test func aClusterShowsTheCountAndTheBestScoreAndItsMembersAreThePlacesItStandsFor() {
        let specs = field()
        let e = engine(specs)
        let handed = e.handOver(Camera.camera(zoom: -8))
        let clusters = handed.filter(\.isCluster)
        #expect(!clusters.isEmpty)
        for c in clusters {
            guard case .cluster(let family, let count, let best) = c.content.kind else { Issue.record("a cluster spec that is not a cluster"); continue }
            let members = c.clusterMembers!.compactMap { e.place(id: $0) }
            #expect(family == .result && count == members.count && members.count == c.clusterMembers!.count && count >= 2)
            let scores = members.compactMap { m -> Int? in if case .result(let r) = m.content.kind { return r.score }; return nil }
            #expect(best == scores.max())
            #expect(c.isSelectable && c.selection == nil && c.priority == .required)
            // Drawn where its best-ranked place is.
            #expect(c.coordinate == members[0].coordinate)
        }
    }

    @Test func everySingleIsRequiredSoMapKitNeverHidesAPlace() {
        let handed = engine(field()).handOver(Camera.camera(zoom: 4))
        let singles = handed.filter { !$0.isCluster }
        #expect(!singles.isEmpty && singles.allSatisfy { $0.priority == .required })
    }

    // MARK: The rules of 3.3

    @Test func theSelectedPinIsNeverInAClusterAndNothingIsDrawnOverIt() {
        let layers = MapLayers(results: Camera.results(Camera.scatter(2000, width: 1280, height: 820)))
        let selectedID = layers.results[40].placeID
        let specs = Camera.specs(layers, selection: .place(selectedID))
        let selected = specs.first { $0.id == "result:\(selectedID.uuidString)" }!
        #expect(selected.clusterFamily == nil && selected.priority == .required && selected.raisesToFront)
        let box = PinClusterer.Box(minX: -64, maxX: 64, minY: -52, maxY: 4)
        let e = ClusterEngine()
        e.setPlaces(specs, sizeFactor: 1) { $0.id == selected.id ? box : nil }
        let camera = Camera.camera()
        let handed = e.handOver(camera)
        #expect(handed.contains { $0.id == selected.id })
        #expect(!handed.contains { $0.clusterMembers?.contains(selected.id) == true })
        #expect(handed.filter { $0.id == selected.id }.count == 1)
        // Selection survives panning: it is handed over wherever the camera is, and never as a member of anything.
        let far = e.handOver(Camera.camera(dx: 12_000, dy: 9_000))
        #expect(far.contains { $0.id == selected.id } && !far.contains { $0.clusterMembers?.contains(selected.id) == true })
        // No cluster or single is drawn over its plate.
        let anchor = MKMapPoint(MapKitBridge.coordinate(selected.coordinate))
        let mpp = Camera.mapPointsPerPoint
        let plate = CGRect(x: anchor.x + box.minX * mpp, y: anchor.y + box.minY * mpp, width: box.width * mpp, height: box.height * mpp)
        for s in handed where s.id != selected.id {
            let p = MKMapPoint(MapKitBridge.coordinate(s.coordinate))
            let f = s.isCluster ? CGSize(width: 58, height: 28) : CGSize(width: 64, height: 28)
            #expect(!plate.intersects(CGRect(x: p.x - f.width / 2 * mpp, y: p.y - f.height * mpp, width: f.width * mpp, height: f.height * mpp)),
                    "\(s.id) is drawn over the selected pin")
        }
    }

    @Test func savedPlacesAndStopsClusterOnlyWithTheirOwnKindAndAResultNeverHidesOne() {
        var layers = MapLayers(results: Camera.results(Camera.scatter(1500, width: 900, height: 600)))
        let savedCoordinates = Camera.scatter(40, width: 900, height: 600, seed: 99)
        layers.saved = savedCoordinates.enumerated().map { i, c in SavedPin(placeID: UUID(), coordinate: c, name: "S\(i)", symbolName: "mountain.2", isOwnSpot: i % 5 == 0) }
        let specs = Camera.specs(layers)
        let e = engine(specs)
        let handed = e.handOver(Camera.camera())
        let kind = Dictionary(uniqueKeysWithValues: specs.map { ($0.id, $0.clusterFamily) })
        for c in handed.filter(\.isCluster) {
            #expect(Set(c.clusterMembers!.map { kind[$0] ?? nil }).count == 1, "a cluster mixes kinds")
        }
        // Every saved place is on the map as itself or in a cluster of saved places.
        let shown = covered(handed)
        for s in layers.saved { #expect(shown.contains("saved:\(s.placeID.uuidString)")) }
    }

    @Test func tappingAClusterHasItsMembersToZoomTo() {
        let e = engine(field())
        let cluster = e.handOver(Camera.camera(zoom: -8)).first(where: \.isCluster)!
        let members = cluster.clusterMembers!.compactMap { e.place(id: $0) }
        #expect(members.count == cluster.clusterMembers!.count)
        #expect(members.allSatisfy { $0.selection != nil })
    }

    // MARK: Stable while panning

    @Test func panningInsideTheWindowHandsOverNothingAndClustersKeepTheirIdentityAcrossHandOvers() {
        let specs = field(2000, width: 5000, height: 3000)
        let e = engine(specs)
        let start = Camera.camera()
        let first = e.handOver(start)
        #expect(!e.needsHandOver(start))
        #expect(!e.needsHandOver(Camera.camera(dx: 250)))
        #expect(!e.needsHandOver(Camera.camera(dx: -250, dy: 150)))
        let farther = Camera.camera(dx: 900, dy: 300)
        #expect(e.needsHandOver(farther))
        let second = e.handOver(farther)
        // The same camera zoom: what is in both hand-overs is the same cluster, the same members, the same picture.
        let before = Dictionary(uniqueKeysWithValues: first.map { ($0.id, $0) })
        let shared = second.filter { before[$0.id] != nil }
        #expect(shared.count > first.count / 3)
        #expect(shared.allSatisfy { before[$0.id] == $0 })
        // And the diff the controller applies touches only what entered or left the window.
        let changes = AnnotationDiff.changes(from: Dictionary(uniqueKeysWithValues: first.map { ($0.id, $0) }), to: second)
        #expect(changes.updated.isEmpty)
        #expect(changes.added.count == second.count - shared.count && changes.removed.count == first.count - shared.count)
    }

    @Test func aPanThatReturnsFindsTheSameClusters() {
        let e = engine(field(2000, width: 5000, height: 3000))
        let a = e.handOver(Camera.camera())
        _ = e.handOver(Camera.camera(dx: 2000, dy: 900))
        let again = e.handOver(Camera.camera())
        #expect(Set(a.map(\.id)) == Set(again.map(\.id)))
        #expect(a.allSatisfy { s in again.contains(s) })
    }

    @Test func crossingABucketSwapsTheLevelAndClustersSplitAsYouZoomIn() {
        let specs = field()
        let e = engine(specs)
        let out = Camera.camera(zoom: -8), near = Camera.camera()
        /// How much of what is in view is drawn as itself rather than inside a cluster.
        func singleShare(_ handed: [AnnotationSpec], _ camera: ClusterEngine.Camera) -> Double {
            let singles = handed.filter { !$0.isCluster && camera.visible.contains(MKMapPoint(MapKitBridge.coordinate($0.coordinate))) }.count
            return Double(singles) / Double(inView(specs, camera).count)
        }
        let zoomedOut = e.handOver(out)
        #expect(e.needsHandOver(near))
        let zoomedIn = e.handOver(near)
        #expect(zoomedOut.contains { $0.isCluster })
        let (shareIn, shareOut) = (singleShare(zoomedIn, near), singleShare(zoomedOut, out))
        #expect(shareIn > 0.05 && shareIn > 10 * shareOut, "drawn as themselves: \(shareIn) zoomed in, \(shareOut) zoomed out")
    }

    @Test func aGestureWithinOneBucketAsksForNoLevelAfterTheFirst() {
        let e = engine(field())
        _ = e.handOver(Camera.camera())
        let levels = e.statistics.levelsComputed
        for i in 1...20 { _ = e.handOver(Camera.camera(dx: Double(i) * 150, dy: Double(i) * 40)) }
        #expect(e.statistics.levelsComputed == levels)
    }

    @Test func aScoreArrivingChangesThePicturesAndKeepsTheLevels() {
        var layers = MapLayers(results: Camera.results(Camera.scatter(2000, width: 4000, height: 3000)))
        let e = engine(Camera.specs(layers))
        let camera = Camera.camera(zoom: -8)
        let before = e.handOver(camera)
        let levels = e.statistics.levelsComputed
        let cluster = before.first(where: \.isCluster)!
        let seedID = cluster.clusterMembers![0]
        let index = layers.results.firstIndex { "result:\($0.placeID.uuidString)" == seedID }!
        layers.results[index].score = 100
        e.setPlaces(Camera.specs(layers), sizeFactor: 1)
        let after = e.handOver(camera)
        #expect(e.statistics.levelsComputed == levels, "a score is a picture, not a position: the level stands")
        #expect(after.count == before.count)
        guard case .cluster(_, _, let best) = after.first(where: { $0.id == cluster.id })!.content.kind else {
            Issue.record("not a cluster")
            return
        }
        #expect(best == 100)
        // A moved place does change the groups.
        layers.results[0].coordinate = Camera.coordinate(3000, 2000)
        e.setPlaces(Camera.specs(layers), sizeFactor: 1)
        _ = e.handOver(camera)
        #expect(e.statistics.levelsComputed > levels)
    }

    @Test func withoutAMapSizeOnlyWhatNeverClustersIsHandedOverAndTheSizeArrivingHandsOverTheRest() {
        var layers = MapLayers(results: Camera.results(Camera.scatter(100)))
        layers.droppedPin = DroppedPin(coordinate: Fixtures.moab)
        let e = engine(Camera.specs(layers))
        #expect(e.handOver(nil).map(\.id) == ["dropped"])
        #expect(!e.needsHandOver(nil))
        #expect(e.needsHandOver(Camera.camera()))
        #expect(e.handOver(Camera.camera()).count > 1)
    }

    // MARK: Levels worked out ahead

    /// Waits for the levels worked out off the main thread to be delivered, by turns of the main actor and not by a deadline on the
    /// clock (BUILD-PLAN rule 16). A level arrives through `MainActor.run`, so only once the main actor is free, and the bundle's first
    /// MapKit host test holds it for a long while: measured 16.7 s with IterMapTests as it was on 681f3dfb (225 tests), 20.5 to 20.9 s
    /// with the camera follow-up's five suites added, which is all of a 20 s deadline. A turn is a 10 ms sleep that measures 13.3 ms
    /// here (4,500 turns ran past the tests' one-minute time limit when no level ever arrived), so 3,000 turns is about 40 s of sleeping:
    /// the budget ends before the time limit and a level that never arrives fails at the test's own expectation. Turns do not count
    /// while the main actor is held, which is what the old deadline did.
    func wait(_ turns: Int = 3_000, until done: () -> Bool) async {
        for _ in 0..<turns where !done() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    @Test(.timeLimit(.minutes(1))) func theNextLevelsAreWorkedOutAheadOffTheMainThreadSoAZoomFindsThemReady() async {
        let e = engine(field())
        _ = e.handOver(Camera.camera())
        #expect(e.statistics.levelsComputedOnMain == 1)
        await wait { e.statistics.levelsComputed == 3 }
        #expect(e.statistics.levelsComputed == 3 && e.statistics.levelsComputedOnMain == 1, "the two neighbouring buckets are worked out off the main thread")
        _ = e.handOver(Camera.camera(zoom: 1))
        _ = e.handOver(Camera.camera(zoom: -1))
        #expect(e.statistics.levelsComputedOnMain == 1, "a step into a neighbouring bucket finds its level ready")
        _ = e.handOver(Camera.camera(zoom: 6))                  // far from any worked-out level: worked out at once
        #expect(e.statistics.levelsComputedOnMain == 2)
    }

    @Test(.timeLimit(.minutes(1))) func aLevelThatArrivesAfterThePlacesChangedIsThrownAway() async {
        var layers = MapLayers(results: Camera.results(Camera.scatter(2000, width: 4000, height: 3000)))
        let e = engine(Camera.specs(layers))
        _ = e.handOver(Camera.camera())                         // asks for the two neighbouring levels off the main thread
        layers.results.removeLast()
        layers.results[0].coordinate = Camera.coordinate(3000, 2000)
        e.setPlaces(Camera.specs(layers), sizeFactor: 1)        // the places changed before they arrived
        await wait { e.statistics.levelsDiscarded == 2 }
        #expect(e.statistics.levelsDiscarded == 2)
        #expect(e.statistics.levelsComputed == 1)
        let handed = e.handOver(Camera.camera(zoom: 1))
        #expect(e.statistics.levelsComputedOnMain == 2, "the discarded level was not used")
        #expect(!covered(handed).contains("result:\(MapDebugHandle.id(1999).uuidString)"))
    }

    // MARK: Time

    @Test func handingOverTenThousandPlacesIsFastOnceTheLevelIsWorkedOut() {
        let specs = field(10_000, width: 6000, height: 4000)
        let e = engine(specs)
        let started = CFAbsoluteTimeGetCurrent()
        _ = e.handOver(Camera.camera())
        let first = (CFAbsoluteTimeGetCurrent() - started) * 1000
        var worst = 0.0
        for i in 1...40 {
            let t = CFAbsoluteTimeGetCurrent()
            _ = e.handOver(Camera.camera(dx: Double(i) * 60))
            worst = max(worst, (CFAbsoluteTimeGetCurrent() - t) * 1000)
        }
        print("map-measure: hand over 10,000 places: first (level worked out) \(String(format: "%.1f", first)) ms, later ones at most \(String(format: "%.2f", worst)) ms (\(BuildKind.name) test build)")
        #expect(first < 1000)
        #expect(worst < 100)
    }
}
