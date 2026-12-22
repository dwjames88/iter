import Foundation
import Testing
@testable import IterCosts

/// The bundled table of state outlines. Each answer was first given by regions/check-lookup.mjs, the same algorithm in JavaScript over
/// the same bytes, which also walked 3.6 million grid points of the lower 48 and found none in two outlines.
@Suite struct StateOutlinesTests {
    @Test func theRulingsTownsAndDC() throws {
        try expectStates([
            ("Great Falls, MT", 47.4942, -111.2833, "MT"),
            ("Libby, MT", 48.3883, -115.5558, "MT"),
            // About 20 km from the Washington line; Spokane is about 29 km from the Idaho line.
            ("Coeur d'Alene, ID", 47.6777, -116.7805, "ID"),
            ("Spokane, WA", 47.6588, -117.4260, "WA"),
            // 77 km north of Montana.
            ("Lethbridge, AB", 49.6935, -112.8418, nil),
            // On the 1:5,000,000 outline of Florida, at the end of the Keys.
            ("Key West, FL", 24.5551, -81.7800, "FL"),
            ("Washington, DC", 38.8951, -77.0364, "DC"),
        ])
    }

    /// The grid is a hundred-thousandth of a degree. A query is rounded to it and the crossing test is integer arithmetic, so a point
    /// on a line is decided exactly. Both states' rings hold the same edge, and a crossing is counted only strictly east of the point and
    /// only for an edge with one end above it: exactly one of the two rings counts a point on the edge, the one to its east, or on an
    /// east-west edge the one to its north. Arizona and New Mexico meet on a meridian, Colorado and Wyoming on a parallel.
    @Test func aPointOnAStateLineBelongsToTheStateEastOrNorthOfIt() throws {
        try expectStates([
            ("one unit west of the AZ and NM line", 36.6, -109.04544, "AZ"),
            ("on the AZ and NM line", 36.6, -109.04543, "NM"),
            ("one unit east of it", 36.6, -109.04542, "NM"),
            ("one unit south of the CO and WY line", 41.0001, -108.4, "CO"),
            ("on the CO and WY line", 41.00011, -108.4, "WY"),
            ("one unit north of it", 41.00012, -108.4, "WY"),
        ])
    }

    /// Point Roberts and the Kentucky Bend are rings of their own, apart from the rest of their state. The last point is a vertex that
    /// Arizona, Colorado, New Mexico and Utah share; the rule gives it to the state north of an east-west edge, which is Colorado.
    @Test func anExclaveIsItsStateAndASharedVertexIsOneState() throws {
        try expectStates([
            ("Point Roberts, WA", 48.985, -123.065, "WA"),
            ("Kentucky Bend, KY", 36.5, -89.53, "KY"),
            ("the vertex shared by AZ, CO, NM and UT", 36.99908, -109.04522, "CO"),
        ])
    }

    @Test func aLakeInsideAStateIsThatState() throws {
        try expectStates([
            ("Lake Okeechobee", 26.95, -80.8, "FL"),
            ("Great Salt Lake", 41.2, -112.6, "UT"),
            // The file is clipped at the shore: the open water of a Great Lake is in no outline, 39 km from Michigan's.
            ("Lake Michigan, mid-lake", 43.5, -87.0, nil),
        ])
    }

    /// The file keeps the Aleutians as rings on both sides of 180 degrees and none comes within 15 km of it (the build script refuses a
    /// file with a vertex within 0.1 degree), so a longitude is never wrapped: beyond 180 it is not a coordinate at all.
    @Test func islandsOnBothSidesOfTheAntimeridian() throws {
        try expectStates([
            ("Honolulu, HI", 21.3069, -157.8583, "HI"),
            ("Hilo, HI", 19.7297, -155.09, "HI"),
            ("Attu, AK, 172.95 east", 52.9, 172.95, "AK"),
            ("Adak, AK, 176.66 west", 51.88, -176.66, "AK"),
            ("open sea at 180 east, 16 km from the Aleutians", 52, 180, nil),
            ("open sea at 180 west, 81 km from Alaska", 52, -180, nil),
        ])
    }

    @Test func aPointJustOffshoreTakesTheNearestOutlineWithinTwoKilometres() throws {
        try expectStates([
            ("the Oregon coast at 44 N, 1.0 km out", 44.0, -124.15, "OR"),
            ("3.4 km out", 44.0, -124.18, nil),
            // The rule has no notion of land: a point across an international line is nearest to the state beside it.
            ("Alberta, 1.2 km from Montana's outline", 49.009, -111.96, "MT"),
            ("Alberta, 5.2 km from it", 49.045, -111.96, nil),
            ("Sonora, 5.1 km from Arizona's outline", 31.287, -110.9, nil),
        ])
    }

    @Test func fourPointsFiveKilometresFromTheFourCornersAreFourStates() throws {
        try expectStates([
            ("north-east", 37.0308, -109.0058, "CO"),
            ("north-west", 37.0308, -109.0846, "UT"),
            ("south-east", 36.9672, -109.0058, "NM"),
            ("south-west", 36.9672, -109.0846, "AZ"),
        ])
    }

    @Test func everyStateAndDCIsThereAndNoTerritoryIs() throws {
        for capital in capitals {
            #expect(try StateOutlines.stateCode(latitude: capital.latitude, longitude: capital.longitude) == capital.code, "\(capital.code)")
        }
        try expectStates([("San Juan, PR", 18.4655, -66.1057, nil), ("Hagatna, GU", 13.4745, 144.7504, nil)])
    }

    @Test func coordinatesThatAreNotOnEarthAreNil() throws {
        let nan = Double.nan, infinity = Double.infinity
        try expectStates([
            ("NaN latitude", nan, -100, nil),
            ("NaN longitude", 40, nan, nil),
            ("infinite latitude", infinity, -100, nil),
            ("negative infinite longitude", 40, -infinity, nil),
            ("latitude 90.0001", 90.0001, -100, nil),
            ("latitude -90.0001", -90.0001, -100, nil),
            ("longitude 180.0001", 40, 180.0001, nil),
            ("longitude -180.0001", 40, -180.0001, nil),
            ("longitude 190 is not wrapped to -170", 52, 190, nil),
            ("the pole", 90, 180, nil),
            ("latitude 0, longitude 0", 0, 0, nil),
        ])
    }

    /// Fixtures/state-points.json: 3,000 fixed points, a third of them within 4 km of an outline's vertex and a tenth on the grid point
    /// nearest an edge, each with the state that Tools/regions/check-lookup.mjs gives it. That JavaScript is what StateOutlines transcribes,
    /// so any difference is one implementation being wrong. Regenerate with `node Tools/regions/make-state-points.mjs
    /// Packages/Iter/Sources/IterCosts/Resources/Regions/state-outlines.bin Packages/Iter/Tests/IterCostsTests/Fixtures/state-points.json`.
    @Test func threeThousandPointsAgreeWithTheJavaScriptReference() throws {
        let points = try JSONDecoder().decode([ReferencePoint].self, from: Data(contentsOf: fixtureURL("state-points.json")))
        #expect(points.count == 3_000)
        #expect(points.contains { $0.state == nil })
        #expect(Set(points.compactMap(\.state)).count == 50)
        let differing = try points.filter { try StateOutlines.stateCode(latitude: $0.latitude, longitude: $0.longitude) != $0.state }
        #expect(differing.isEmpty, "\(differing.count) differ, the first: \(differing.prefix(3))")
    }

    // MARK: the rule on small tables

    /// A hole is a ring inside the state's other ring, and needs no flag. The outer square is 0.1 degree and the hole 0.04 degree, so the
    /// middle of the hole is 2.2 km from the nearest outline and a point 0.6 km from the hole's edge is within the tolerance.
    @Test func aHoleIsNotInsideUnlessAnOutlineIsWithinTwoKilometres() throws {
        let holed = try StateOutlines(data: bytes(table("HH", [square(0, 0, 10_000, 10_000), square(3_000, 3_000, 7_000, 7_000)])))
        #expect(holed.code(latitude: 0.01, longitude: 0.01) == "HH")
        #expect(holed.code(latitude: 0.05, longitude: 0.035) == "HH")
        #expect(holed.code(latitude: 0.05, longitude: 0.05) == nil)
        #expect(holed.code(latitude: 0.05, longitude: 0.5) == nil)
    }

    /// A point on the line two outlines share is on the box of both, and the box test includes the box's own edge: the point belongs to the
    /// state east of the line, or north of it. Were the test one grid unit tighter, neither ring would be tried and the nearest-outline rule
    /// would name the first state of the table.
    @Test func aPointOnTheBoxOfARingIsStillInsideIt() throws {
        let sideBySide = try StateOutlines(data: bytes(table([("AA", [square(0, 0, 10_000, 10_000)]), ("BB", [square(10_000, 0, 20_000, 10_000)])])))
        #expect(sideBySide.code(latitude: 0.05, longitude: 0.09999) == "AA")
        #expect(sideBySide.code(latitude: 0.05, longitude: 0.1) == "BB")
        let stacked = try StateOutlines(data: bytes(table([("AA", [square(0, 0, 10_000, 10_000)]), ("BB", [square(0, 10_000, 10_000, 20_000)])])))
        #expect(stacked.code(latitude: 0.09999, longitude: 0.05) == "AA")
        #expect(stacked.code(latitude: 0.1, longitude: 0.05) == "BB")
    }

    /// The reader checks every count, offset and vertex, so that no table can make the lookup read past the words or overflow.
    @Test func aDamagedTableIsAnErrorNotACrash() throws {
        let good = table("HH", [square(0, 0, 10_000, 10_000)])
        let whole = bytes(good)
        _ = try StateOutlines(data: whole)
        // Indices into `good`: 0 version, 1 scale, 2 states, 3 code, 4 rings, 5 to 8 the box, 9 vertices, 18 the last vertex's x.
        func changed(_ index: Int, to value: Int32) -> Data {
            var words = good
            words[index] = value
            return bytes(words)
        }
        let damaged: [(name: String, data: Data)] = [
            ("empty", Data()),
            ("not whole words", whole.dropLast(1)),
            ("header only", whole.prefix(12)),
            ("a ring cut short", whole.dropLast(4)),
            ("a word too many", whole + Data(count: 4)),
            ("another version", changed(0, to: 2)),
            ("another scale", changed(1, to: 1_000)),
            ("no states", changed(2, to: 0)),
            ("a state count past the end", changed(2, to: 2)),
            ("a code that is not two capitals", changed(3, to: 0)),
            ("a negative ring count", changed(4, to: -1)),
            ("a ring count past the end", changed(4, to: .max)),
            ("a vertex count past the end", changed(9, to: .max)),
            ("a box that misses a vertex", changed(5, to: 5_000)),
            ("an open ring", changed(18, to: 5)),
            ("a ring of two vertices", bytes(table("HH", [[(0, 0), (1, 1)]]))),
            // On these the products of the crossing test would overflow Int.
            ("vertices at the ends of Int32", bytes(table("HH", [square(Int(Int32.min), Int(Int32.min), Int(Int32.max), Int(Int32.max))]))),
            ("a longitude beyond 180 degrees", bytes(table("HH", [square(0, 0, 18_000_001, 10_000)]))),
            ("a latitude beyond 90 degrees", bytes(table("HH", [square(0, 0, 10_000, 9_000_001)]))),
        ]
        for (name, data) in damaged {
            #expect(throws: StateOutlinesError.malformed, "\(name)") { _ = try StateOutlines(data: data) }
        }
    }
}

/// One row of Fixtures/state-points.json: [latitude, longitude, USPS code or null].
private struct ReferencePoint: Decodable {
    let latitude: Double, longitude: Double
    let state: String?

    init(from decoder: any Decoder) throws {
        var row = try decoder.unkeyedContainer()
        latitude = try row.decode(Double.self)
        longitude = try row.decode(Double.self)
        state = try row.decodeNil() ? nil : row.decode(String.self)
    }
}

private func expectStates(_ places: [(name: String, latitude: Double, longitude: Double, state: String?)]) throws {
    for place in places {
        #expect(try StateOutlines.stateCode(latitude: place.latitude, longitude: place.longitude) == place.state, "\(place.name)")
    }
}

/// A closed square on the table's grid (a unit is a hundred-thousandth of a degree).
private func square(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) -> [(x: Int, y: Int)] {
    [(x0, y0), (x1, y0), (x1, y1), (x0, y1), (x0, y0)]
}

/// One state in the layout that Tools/regions/build-state-outlines.mjs writes.
private func table(_ code: String, _ rings: [[(x: Int, y: Int)]]) -> [Int32] {
    table([(code, rings)])
}

private func table(_ states: [(code: String, rings: [[(x: Int, y: Int)]])]) -> [Int32] {
    var words: [Int32] = [1, 100_000, Int32(states.count)]
    for (code, rings) in states {
        words += [Int32(code.utf8.first!) << 8 | Int32(code.utf8.last!), Int32(rings.count)]
        for ring in rings {
            let xs = ring.map { $0.x }, ys = ring.map { $0.y }
            words += [xs.min()!, ys.min()!, xs.max()!, ys.max()!, ring.count].map { Int32($0) }
            words += ring.flatMap { [Int32($0.x), Int32($0.y)] }
        }
    }
    return words
}

private func bytes(_ words: [Int32]) -> Data {
    words.withUnsafeBytes { Data($0) }
}

/// The state capitals of the 50 states, and Washington for DC.
private let capitals: [(code: String, latitude: Double, longitude: Double)] = [
    ("AL", 32.3792, -86.3077), ("AK", 58.3019, -134.4197), ("AZ", 33.4484, -112.0740),
    ("AR", 34.7465, -92.2896), ("CA", 38.5816, -121.4944), ("CO", 39.7392, -104.9903),
    ("CT", 41.7658, -72.6734), ("DE", 39.1582, -75.5244), ("DC", 38.9072, -77.0369),
    ("FL", 30.4383, -84.2807), ("GA", 33.7490, -84.3880), ("HI", 21.3069, -157.8583),
    ("ID", 43.6150, -116.2023), ("IL", 39.7817, -89.6501), ("IN", 39.7684, -86.1581),
    ("IA", 41.5868, -93.6250), ("KS", 39.0473, -95.6752), ("KY", 38.2009, -84.8733),
    ("LA", 30.4515, -91.1871), ("ME", 44.3106, -69.7795), ("MD", 38.9784, -76.4922),
    ("MA", 42.3601, -71.0589), ("MI", 42.7325, -84.5555), ("MN", 44.9537, -93.0900),
    ("MS", 32.2988, -90.1848), ("MO", 38.5767, -92.1735), ("MT", 46.5891, -112.0391),
    ("NE", 40.8136, -96.7026), ("NV", 39.1638, -119.7674), ("NH", 43.2081, -71.5376),
    ("NJ", 40.2206, -74.7597), ("NM", 35.6870, -105.9378), ("NY", 42.6526, -73.7562),
    ("NC", 35.7796, -78.6382), ("ND", 46.8083, -100.7837), ("OH", 39.9612, -82.9988),
    ("OK", 35.4676, -97.5164), ("OR", 44.9429, -123.0351), ("PA", 40.2732, -76.8867),
    ("RI", 41.8240, -71.4128), ("SC", 34.0007, -81.0348), ("SD", 44.3683, -100.3510),
    ("TN", 36.1627, -86.7816), ("TX", 30.2672, -97.7431), ("UT", 40.7608, -111.8910),
    ("VT", 44.2601, -72.5754), ("VA", 37.5407, -77.4360), ("WA", 47.0379, -122.9007),
    ("WV", 38.3498, -81.6326), ("WI", 43.0731, -89.4012), ("WY", 41.1400, -104.8202),
]
