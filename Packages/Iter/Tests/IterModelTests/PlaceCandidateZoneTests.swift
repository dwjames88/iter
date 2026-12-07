import Foundation
import Testing
@testable import IterModel

/// `PlaceCandidate.timeZoneIdentifier`: optional, defaulted, and a value stored before it existed still decodes.
@Suite struct PlaceCandidateZoneTests {
    private func roundTrip<T: Codable>(_ value: T) throws -> T { try JSONDecoder().decode(T.self, from: JSONEncoder().encode(value)) }

    @Test func aCandidateWithAZoneRoundTrips() throws {
        let c = PlaceCandidate(name: "Delicate Arch", coordinate: Coordinate(latitude: 38.74, longitude: -109.5), featureKinds: [.arch], source: "apple.search",
                               externalID: "I1", timeZoneIdentifier: "America/Denver")
        #expect(try roundTrip(c) == c && (try roundTrip(c)).timeZoneIdentifier == "America/Denver")
    }

    @Test func aCandidateWithNoZoneWritesNoKeyAndDecodesAsNil() throws {
        let c = PlaceCandidate(name: "X", source: "osm")
        let json = String(decoding: try JSONEncoder().encode(c), as: UTF8.self)
        #expect(c.timeZoneIdentifier == nil && !json.contains("timeZoneIdentifier"))
        #expect(try roundTrip(c).timeZoneIdentifier == nil)
    }

    /// What a cache written by an earlier version holds: a full candidate, every key but the new one.
    @Test func aValueStoredBeforeTheFieldExistedStillDecodes() throws {
        let old = #"""
        {"name":"Delicate Arch","coordinate":{"latitude":38.74,"longitude":-109.5},"elevationMeters":1500,"featureKinds":["arch"],
         "source":"osm","externalID":"node/1","citations":[],"mentionCount":4,"snippet":"s"}
        """#
        let c = try JSONDecoder().decode(PlaceCandidate.self, from: Data(old.utf8))
        #expect(c.name == "Delicate Arch" && c.mentionCount == 4 && c.elevationMeters == 1500 && c.timeZoneIdentifier == nil)
        #expect(c.id == "osm:node/1", "the identity does not depend on the zone")
    }

    @Test func theInitialiserStillTakesEveryOldCall() {
        let c = PlaceCandidate(name: "A", coordinate: Coordinate(latitude: 1, longitude: 2), elevationMeters: 3, featureKinds: [.arch], source: "osm",
                               externalID: "e", citations: [], mentionCount: 1, snippet: "s")
        #expect(c.timeZoneIdentifier == nil)
        // The zone does not make two candidates different places by id.
        var z = c
        z.timeZoneIdentifier = "America/Denver"
        #expect(z.id == c.id && z != c)
    }
}
