import Foundation
import IterFeatures
import IterModel
import Testing
@testable import IterMap

/// Which pin the map draws for what, and how it clusters (DESIGN.md 3.2 and 3.3), with no map.
@Suite struct AnnotationFlattenerTests {
    func specs(_ layers: MapLayers, selection: MapSelection? = nil, region: GeoRegion? = nil) -> [String: AnnotationSpec] {
        Dictionary(AnnotationFlattener(layers: layers, selection: selection, visibleRegion: region).specs().map { ($0.id, $0) },
                   uniquingKeysWith: { a, _ in a })
    }

    @Test func resultsClusterAsResultAndRankDecidesPriority() {
        let ids = (0..<12).map { _ in UUID() }
        let layers = MapLayers(results: ids.enumerated().map { Fixtures.result($1, rank: $0 + 1) })
        let s = specs(layers)
        #expect(s.count == 12)
        for (i, id) in ids.enumerated() {
            let spec = s["result:\(id.uuidString)"]
            #expect(spec?.clusteringIdentifier == "result")
            #expect(spec?.priority == (i + 1 <= 10 ? .high : .low))
            #expect(spec?.selection == .place(id))
        }
    }

    @Test func savedPlacesAndOwnSpotsClusterOnlyWithEachOtherAndAreRequired() {
        let a = UUID(), b = UUID()
        let s = specs(MapLayers(saved: [Fixtures.saved(a), Fixtures.saved(b, own: true)]))
        #expect(s["saved:\(a.uuidString)"]?.clusteringIdentifier == "saved")
        #expect(s["saved:\(b.uuidString)"]?.clusteringIdentifier == "saved")
        #expect(s["saved:\(a.uuidString)"]?.priority == .required)
    }

    @Test func savedPlacesDropToHighWhileATripIsOpen() {
        let a = UUID()
        let (trip, _) = Fixtures.trip()
        let s = specs(MapLayers(saved: [Fixtures.saved(a)], trip: trip))
        #expect(s["saved:\(a.uuidString)"]?.priority == .high)
    }

    @Test func aSavedPlaceThatIsAlsoAResultDrawsAsTheResultWithTheBookmarkBadge() {
        let id = UUID()
        let s = specs(MapLayers(results: [Fixtures.result(id)], saved: [Fixtures.saved(id)]))
        #expect(s.count == 1)
        guard case .result(let r)? = s["result:\(id.uuidString)"]?.content.kind else { Issue.record("expected a result pin"); return }
        #expect(r.saved)
    }

    @Test func aPlaceThatIsAStopOfTheOpenTripDrawsOnlyAsTheStop() {
        let id = UUID()
        let (trip, stops) = Fixtures.trip(stops: [(id, 1, 0)])
        let s = specs(MapLayers(results: [Fixtures.result(id)], saved: [Fixtures.saved(id)], trip: trip))
        #expect(s.count == 1)
        #expect(s["stop:\(stops[0].stopID.uuidString)"] != nil)
    }

    @Test func stopsClusterByDayAndTheActiveDayIsRequired() {
        let (trip, stops) = Fixtures.trip(stops: [(nil, 1, 0), (nil, 1, 1)], activeDay: 0)
        let s = specs(MapLayers(trip: trip))
        let active = s["stop:\(stops[0].stopID.uuidString)"]
        let other = s["stop:\(stops[1].stopID.uuidString)"]
        #expect(active?.clusteringIdentifier == "stop" && active?.priority == .required)
        #expect(other?.clusteringIdentifier == "stop-dim" && other?.priority == .high)
        #expect(other?.content.reuseIdentifier == "stop-dim")
    }

    @Test func theSelectedPinLeavesClusteringIsRequiredAndGoesToTheFront() {
        let id = UUID(), other = UUID()
        let layers = MapLayers(results: [Fixtures.result(id), Fixtures.result(other, rank: 2)])
        let s = specs(layers, selection: .place(id))
        let selected = s["result:\(id.uuidString)"]
        #expect(selected?.clusteringIdentifier == nil)
        #expect(selected?.priority == .required)
        #expect(selected?.raisesToFront == true)
        #expect(selected?.content.isSelected == true)
        #expect(selected?.content.name == "Mesa Arch")
        #expect(s["result:\(other.uuidString)"]?.clusteringIdentifier == "result")
        #expect(s["result:\(other.uuidString)"]?.raisesToFront == false)
    }

    @Test func theTimeIsOnlyInTheSelectedImageSoUnselectedPinsShareImages() {
        let a = UUID(), b = UUID()
        let layers = MapLayers(results: [Fixtures.result(a, score: 58), Fixtures.result(b, rank: 2, score: 58)])
        let s = specs(layers, selection: .place(a))
        #expect(s["result:\(b.uuidString)"]?.content != s["result:\(a.uuidString)"]?.content)
        let t = specs(layers)
        // Two unselected results with the same score, window and state are the same picture.
        #expect(t["result:\(a.uuidString)"]?.content == t["result:\(b.uuidString)"]?.content)
    }

    @Test func aSelectedStopThroughItsPlaceOrItsStopId() {
        let place = UUID()
        let (trip, stops) = Fixtures.trip(stops: [(place, 1, 0)])
        let layers = MapLayers(trip: trip)
        let viaPlace = AnnotationFlattener(layers: layers, selection: .place(place), visibleRegion: nil)
        let viaStop = AnnotationFlattener(layers: layers, selection: .stop(tripID: trip.tripID, stopID: stops[0].stopID), visibleRegion: nil)
        #expect(viaPlace.selectedAnnotationID() == "stop:\(stops[0].stopID.uuidString)")
        #expect(viaStop.selectedAnnotationID() == "stop:\(stops[0].stopID.uuidString)")
        #expect(viaPlace.specs().first?.content.isSelected == true)
    }

    @Test func theDroppedPinIsAlwaysSelectedNeverClusteredAndRequired() {
        let s = specs(MapLayers(droppedPin: DroppedPin(coordinate: Fixtures.moab)))
        let d = s["dropped"]
        #expect(d?.content.isSelected == true)
        #expect(d?.clusteringIdentifier == nil)
        #expect(d?.priority == .required)
    }

    @Test func lowConfidenceAndNoScoreAreDistinctPictures() {
        let a = UUID(), b = UUID(), c = UUID()
        let s = specs(MapLayers(results: [Fixtures.result(a), Fixtures.result(b, rank: 2, low: true), Fixtures.result(c, rank: 3, score: nil)]))
        let contents = Set([s["result:\(a.uuidString)"]!.content, s["result:\(b.uuidString)"]!.content, s["result:\(c.uuidString)"]!.content])
        #expect(contents.count == 3)
    }

    // MARK: Legs and light

    func legs() -> (TripLayer, [StopPin]) {
        let path = [Coordinate(latitude: 38.5, longitude: -109.5), Coordinate(latitude: 38.6, longitude: -109.4)]
        var (trip, stops) = Fixtures.trip(stops: [(nil, 1, 0), (nil, 2, 0), (nil, 1, 1)], activeDay: 0)
        trip.legs = [
            LegValue(id: "ok", day: 0, path: path, durationText: "28 min"),
            LegValue(id: "tight", day: 0, path: path, durationText: "1 h 28 min", flag: .tight, flagText: "Tight"),
            LegValue(id: "otherDay", day: 1, path: path, durationText: "3 h", flag: .doesNotFit, flagText: "Does not fit"),
        ]
        return (trip, stops)
    }

    @Test func legLabelsOnlyOnTheSelectedLegAndFlaggedLegsOfTheActiveDay() {
        var (trip, _) = legs()
        var s = specs(MapLayers(trip: trip))
        #expect(s["leg-label:ok"] == nil)
        #expect(s["leg-label:tight"] != nil)
        #expect(s["leg-label:otherDay"] == nil)
        trip.selectedLegID = "ok"
        s = specs(MapLayers(trip: trip))
        #expect(s["leg-label:ok"] != nil)
    }

    @Test func oneDirectionMarkAtTheMiddleOfEachLegOfTheActiveDay() {
        let (trip, _) = legs()
        let s = specs(MapLayers(trip: trip))
        #expect(s["leg-direction:ok"] != nil && s["leg-direction:tight"] != nil)
        #expect(s["leg-direction:otherDay"] == nil)
        #expect(s["leg-direction:ok"]?.priority == .high)
        #expect(s["leg-direction:ok"]?.clusteringIdentifier == nil)
        guard case .legDirection(let b)? = s["leg-direction:ok"]?.content.kind else { Issue.record("expected a direction"); return }
        #expect(b % 5 == 0)
    }

    @Test func lightLabelsSitWhereTheirLinesEndAndHideBeyondThreeHundredKilometres() throws {
        let origin = Fixtures.moab
        let light = LightDirectionLayer(origin: origin, lines: [LightLine(kind: .sunrise, bearing: 119, labelText: "7:24 AM · 119° ESE", window: .goldenMorning)])
        let near = GeoRegion(center: origin, latitudeDelta: 0.3, longitudeDelta: 0.2)
        let s = specs(MapLayers(lightDirection: light), region: near)
        let label = try #require(s["light-label:sunrise"])
        let metersPerDegree = Coordinate.earthRadiusMeters * .pi / 180
        let shorter = min(0.3 * metersPerDegree, 0.2 * metersPerDegree * cos(origin.latitude * .pi / 180))
        #expect(abs(origin.distance(to: label.coordinate) - 0.42 * shorter) < 20)
        #expect(abs(origin.bearing(to: label.coordinate) - 119) < 0.2)
        let far = GeoRegion(center: origin, latitudeDelta: 4, longitudeDelta: 4)
        #expect(specs(MapLayers(lightDirection: light), region: far).isEmpty)
        #expect(specs(MapLayers(lightDirection: light), region: nil).isEmpty)
    }

    @Test func theSelectedPinsNameMovesAboveWhileLightDirectionIsDrawn() {
        let id = UUID()
        let light = LightDirectionLayer(origin: Fixtures.moab, lines: [])
        let s = specs(MapLayers(results: [Fixtures.result(id)], lightDirection: light), selection: .place(id))
        #expect(s["result:\(id.uuidString)"]?.content.nameAbove == true)
        let t = specs(MapLayers(results: [Fixtures.result(id)]), selection: .place(id))
        #expect(t["result:\(id.uuidString)"]?.content.nameAbove == false)
    }
}

@Suite struct AnnotationDiffTests {
    func spec(_ i: Int, score: Int = 50, at lat: Double = 38.5) -> AnnotationSpec {
        AnnotationSpec(id: "r\(i)", coordinate: Coordinate(latitude: lat, longitude: -109.5),
                       content: PinContent(kind: .result(.init(score: score, window: .goldenEvening, timeText: nil, lowConfidence: false, saved: false))),
                       title: "t", selection: nil, clusteringIdentifier: "result", priority: .low, raisesToFront: false, isDraggable: false)
    }

    @Test func nothingChangedIsAnEmptyDiff() {
        let old = Dictionary(uniqueKeysWithValues: (0..<2000).map { ("r\($0)", spec($0)) })
        let changes = AnnotationDiff.changes(from: old, to: (0..<2000).map { spec($0) })
        #expect(changes.isEmpty)
    }

    @Test func aScoreArrivingTouchesOnlyThatAnnotation() {
        let old = Dictionary(uniqueKeysWithValues: (0..<2000).map { ("r\($0)", spec($0)) })
        var next = (0..<2000).map { spec($0) }
        next[1234] = spec(1234, score: 91)
        let changes = AnnotationDiff.changes(from: old, to: next)
        #expect(changes.updated.map(\.id) == ["r1234"])
        #expect(changes.added.isEmpty && changes.removed.isEmpty)
    }

    @Test func addedAndRemovedByStableId() {
        let old = Dictionary(uniqueKeysWithValues: (0..<10).map { ("r\($0)", spec($0)) })
        let next = (5..<15).map { spec($0) }
        let changes = AnnotationDiff.changes(from: old, to: next)
        #expect(changes.added.map(\.id).sorted() == (10..<15).map { "r\($0)" }.sorted())
        #expect(changes.removed == (0..<5).map { "r\($0)" })
        #expect(changes.updated.isEmpty)
    }

    @Test func reorderingChangesNothing() {
        let old = Dictionary(uniqueKeysWithValues: (0..<50).map { ("r\($0)", spec($0)) })
        let changes = AnnotationDiff.changes(from: old, to: (0..<50).reversed().map { spec($0) })
        #expect(changes.isEmpty)
    }
}
