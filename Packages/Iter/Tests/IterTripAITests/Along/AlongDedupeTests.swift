import Testing
import IterModel
import IterPlan
@testable import IterTripAI

// One place from several sources. Distances are on `Coordinate.distance`'s sphere, built due north (worked in Python: 120 m is
// 120.0000000001 m).

private let choteau = c(47.8125, -112.1836)

@Suite struct AlongDedupeMerge {
    /// "Choteau Cafe" twice, 120 m apart, from OpenStreetMap and Apple: one place, two sources, Apple's point
    /// and Place ID however the two arrive.
    @Test func oneCafeFromTwoSourcesIsOneRowWithTwoSources() throws {
        let osm = candidate("Choteau Cafe", north(of: choteau, meters: 120), id: "osm-1", kinds: [.food], sources: [.openSource("osm")])
        let apple = candidate("Choteau Cafe", choteau, id: "apple-1", placeID: "I-cafe", kinds: [.food], sources: [.appleMaps])
        let merged = AlongDedupe.merge([osm, apple])
        #expect(merged.count == 1)
        let place = try #require(merged.first)
        #expect(place.sources == [.appleMaps, .openSource("osm")] && place.coordinate == choteau && place.placeID == "I-cafe")
        #expect(place.id == "apple-1" && place.kinds == [.food])
    }

    @Test func theSameNameMergesWithin300MetresAndNotBeyond() {
        let a = candidate("Choteau Cafe", choteau, id: "a", sources: [.appleMaps])
        #expect(AlongDedupe.merge([a, candidate("Choteau Cafe", north(of: choteau, meters: 299), id: "b", sources: [.openSource("osm")])]).count == 1)
        #expect(AlongDedupe.merge([a, candidate("Choteau Cafe", north(of: choteau, meters: 301), id: "b", sources: [.openSource("osm")])]).count == 2)
    }

    /// Two Place IDs are two places however close; one Place ID is one place however far; names match by `DiscoveryNames`.
    @Test func placeIDsDecideBeforeNamesAndNamesMatchAsFindMatchesThem() {
        let near = AlongDedupe.merge([candidate("Exxon", choteau, id: "a", placeID: "I-1"),
                                      candidate("Exxon", north(of: choteau, meters: 50), id: "b", placeID: "I-2")])
        #expect(near.count == 2)
        let far = AlongDedupe.merge([candidate("Exxon", choteau, id: "a", placeID: "I-1"),
                                     candidate("Exxon Mobil", north(of: choteau, meters: 2_000), id: "b", placeID: "I-1")])
        #expect(far.count == 1)
        let lake = AlongDedupe.merge([candidate("Lake McDonald", choteau, id: "a", kinds: [.viewpoints], sources: [.openSource("osm")]),
                                      candidate("McDonald Lake", north(of: choteau, meters: 100), id: "b", kinds: [.photo], sources: [.curated])])
        #expect(lake.count == 1 && lake.first?.kinds == [.viewpoints, .photo] && lake.first?.sources == [.curated, .openSource("osm")])
    }
}

extension AlongDedupeMerge {
    /// Two Shell stations 400 m apart with different Place IDs and an OpenStreetMap "Shell" with none, 150 m from the first
    /// and 250 m from the second. The OSM result joins the NEAREST, never both, and the two Place IDs stay two places. Same result for
    /// all six arrival orders.
    @Test func differentPlaceIDsNeverJoinThroughAThirdAndArrivalOrderDoesNotMatter() {
        let p1 = candidate("Shell", choteau, id: "P1", placeID: "I-1", sources: [.appleMaps])
        let osm = candidate("Shell", north(of: choteau, meters: 150), id: "O", sources: [.openSource("osm")])
        let p2 = candidate("Shell", north(of: choteau, meters: 400), id: "P2", placeID: "I-2", sources: [.appleMaps])
        let orders = [[p1, osm, p2], [p1, p2, osm], [osm, p1, p2], [osm, p2, p1], [p2, p1, osm], [p2, osm, p1]]
        for order in orders {
            let merged = AlongDedupe.merge(order)
            #expect(merged.map(\.id) == ["P1", "P2"])
            #expect(merged.map(\.placeID) == ["I-1", "I-2"])
            #expect(merged.first?.sources == [.appleMaps, .openSource("osm")] && merged.last?.sources == [.appleMaps])
        }
    }
}

@Suite struct AlongDedupeInTrip {
    /// Already in this trip: a stop's Place ID anywhere, or within 150 m of a stop or of the start place; 151 m is not.
    @Test func placesAlreadyInTheTripAreDroppedAndCounted() {
        let m = Montana()
        let libby = m.libby.place.coordinate
        let candidates = [
            candidate("Libby Stop", c(10, 10), id: "byID", placeID: "I-libby"),
            candidate("Near Libby", north(of: libby, meters: 149), id: "149"),
            candidate("By Libby", north(of: libby, meters: 151), id: "151"),
            candidate("Great Falls Gas", north(of: m.greatFalls.coordinate, meters: 149), id: "start"),
        ]
        let (kept, inTrip) = AlongDedupe.excludingStops(candidates, trip: m.trip, start: m.greatFalls)
        #expect(kept.map(\.id) == ["151"] && inTrip == 3)
    }

    /// His own saved place that a stop already uses is in the trip whatever its coordinate.
    @Test func hisSavedPlaceThatIsAlreadyAStopIsInTheTrip() {
        let m = Montana()
        let saved = candidate("Whitefish", c(0, 0), id: "s", saved: m.whitefish.place.id, sources: [.saved])
        #expect(AlongDedupe.excludingStops([saved], trip: m.trip, start: nil).inTrip == 1)
    }

    /// The order of steps 6 and 7: merged, then placed against the line (beyond 8 km dropped), then the trip's own counted.
    @Test func rowsAreMergedPlacedAndThenCheckedAgainstTheTrip() {
        let m = Montana()
        let line = m.line()
        let libby = m.libby.place.coordinate, sandpoint = m.sandpoint.place.coordinate
        let cafe = offset(from: libby, to: sandpoint, fraction: 0.5, meters: 3_000)
        let candidates = [
            candidate("Halfway Cafe", cafe, id: "osm", kinds: [.food], sources: [.openSource("osm")]),
            candidate("Halfway Cafe", north(of: cafe, meters: 100), id: "apple", placeID: "I-h", kinds: [.food], sources: [.appleMaps]),
            candidate("Far Cafe", offset(from: libby, to: sandpoint, fraction: 0.5, meters: 9_000), id: "far", kinds: [.food]),
            candidate("Libby Gas", north(of: libby, meters: 40), id: "libby"),
        ]
        let (rows, inTrip) = AlongRow.rows(from: candidates, route: line, trip: m.trip, start: m.greatFalls)
        #expect(rows.map(\.id) == ["apple"] && inTrip == 1)
        #expect(rows.first?.candidate.sources == [.appleMaps, .openSource("osm")] && rows.first?.facts.legKey == LegKey(m.libby.id, m.sandpoint.id))
    }
}
