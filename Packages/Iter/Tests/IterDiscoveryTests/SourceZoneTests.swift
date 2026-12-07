import Foundation
import IterModel
import IterSources
import Testing
@testable import IterDiscovery

/// A zone a source states for a place (MapKit's map item `timeZone`) travels with the candidate through verification, the merger and the
/// ranker to the `DiscoveredPlace`: used only if `TimeZone(identifier:)` accepts it, a stated zone beats none, and two different stated
/// zones for one merged place leave it unstated (the app then falls back to the next basis) rather than picking one silently.
@Suite("Source time zone through the pipeline")
struct SourceZoneTests {
    private func zoned(_ name: String, _ lat: Double, _ lon: Double, source: SourceID, id: String, zone: String?) -> PlaceCandidate {
        var c = candidate(name, lat, lon, kinds: [.viewpoint], source: source, externalID: id)
        c.timeZoneIdentifier = zone
        return c
    }

    // MARK: Verification

    @Test func aStatedZoneThatTheSystemAcceptsIsKept() {
        let out = verified([zoned("A View", 36.6, -118.1, source: mapkitSearchID, id: "a", zone: "America/Los_Angeles")])
        #expect(out.first?.timeZoneIdentifier == "America/Los_Angeles")
    }

    @Test func aCandidateThatStatesNoZoneHasNone() {
        #expect(verified([zoned("A View", 36.6, -118.1, source: osmID, id: "n/1", zone: nil)]).first?.timeZoneIdentifier == nil)
    }

    @Test func anIdentifierTheSystemDoesNotAcceptIsTreatedAsAbsent() {
        for bad in ["", "   ", "Not/AZone", "Pacific", "America/Los Angeles", "america/denver", "🌎"] {
            let out = verified([zoned("A View", 36.6, -118.1, source: mapkitSearchID, id: "a", zone: bad)])
            #expect(out.count == 1 && out[0].timeZoneIdentifier == nil, "\"\(bad)\" is not a zone")
        }
        #expect(CandidateVerifier.statedZone(nil) == nil)
    }

    @Test func aZoneIsKeptAsTheSystemSpellsItAndWhatTheSystemAcceptsIsUsed() {
        #expect(CandidateVerifier.statedZone("America/Phoenix") == "America/Phoenix")
        #expect(CandidateVerifier.statedZone("Etc/GMT+7") == "Etc/GMT+7")
        // The rule is "`TimeZone(identifier:)` accepts it", so what it accepts under another spelling is carried as the system spells it.
        #expect(CandidateVerifier.statedZone("UTC") == TimeZone(identifier: "UTC")?.identifier)
        #expect(CandidateVerifier.statedZone("UTC+7:00") == TimeZone(identifier: "UTC+7:00")?.identifier && CandidateVerifier.statedZone("UTC+7:00") != nil)
        #expect(CandidateVerifier.statedZone("america/denver") == nil, "the system does not accept the lower-case spelling")
    }

    // MARK: The merger

    @Test func mergedCandidatesThatAgreeKeepTheZone() {
        let merged = DiscoveryMerger.merge(verified([
            zoned("Alabama View", 36.6000, -118.1100, source: osmID, id: "n/1", zone: "America/Los_Angeles"),
            zoned("Alabama View", 36.60003, -118.1100, source: mapkitSearchID, id: "mk-1", zone: "America/Los_Angeles"),
        ]))
        #expect(merged.count == 1 && merged[0].timeZoneIdentifier == "America/Los_Angeles")
    }

    @Test func aStatedZoneBeatsNoneWhicheverSourceStatesIt() {
        for stating in [0, 1] {
            let pair = [
                zoned("Alabama View", 36.6000, -118.1100, source: osmID, id: "n/1", zone: stating == 0 ? "America/Los_Angeles" : nil),
                zoned("Alabama View", 36.60003, -118.1100, source: mapkitSearchID, id: "mk-1", zone: stating == 1 ? "America/Los_Angeles" : nil),
            ]
            let merged = DiscoveryMerger.merge(verified(pair))
            #expect(merged.count == 1 && merged[0].timeZoneIdentifier == "America/Los_Angeles", "stated by candidate \(stating)")
            // And in the other arrival order: the merge never depends on it.
            #expect(DiscoveryMerger.merge(verified(pair.reversed())).first?.timeZoneIdentifier == "America/Los_Angeles")
        }
    }

    @Test func twoDifferentStatedZonesLeaveTheMergedPlaceUnstatedNotPickedByOneSource() {
        let pair = [
            zoned("Border View", 36.9990, -111.5000, source: osmID, id: "n/1", zone: "America/Phoenix"),
            zoned("Border View", 36.99903, -111.5000, source: mapkitSearchID, id: "mk-1", zone: "America/Denver"),
        ]
        for order in [pair, pair.reversed()] {
            let merged = DiscoveryMerger.merge(verified(order, in: DiscoveryArea(name: "Border", region: GeoRegion(center: Coordinate(latitude: 37, longitude: -111.5), latitudeDelta: 1, longitudeDelta: 1))))
            #expect(merged.count == 1 && merged[0].timeZoneIdentifier == nil, "no zone rather than a silent pick")
        }
    }

    @Test func threeSourcesWhereOneDisagreesAlsoLeaveItUnstated() {
        let merged = DiscoveryMerger.merge(verified([
            zoned("Alabama View", 36.6000, -118.1100, source: osmID, id: "n/1", zone: "America/Los_Angeles"),
            zoned("Alabama View", 36.60003, -118.1100, source: mapkitSearchID, id: "mk-1", zone: "America/Los_Angeles"),
            zoned("Alabama View", 36.60001, -118.1100, source: .applePOI, id: "mk-2", zone: "America/Denver"),
        ]))
        #expect(merged.count == 1 && merged[0].timeZoneIdentifier == nil)
    }

    @Test func aPlaceNothingMergedWithKeepsItsOwnZone() {
        let merged = DiscoveryMerger.merge(verified([zoned("Lonely View", 36.61, -118.05, source: mapkitSearchID, id: "mk-7", zone: "America/Los_Angeles")]))
        #expect(merged.first?.timeZoneIdentifier == "America/Los_Angeles")
    }

    // MARK: Through the engine to the DiscoveredPlace

    @Test func theEngineCarriesAStatedZoneToTheRankedPlaceAndNoneWhereNoSourceStatedOne() async {
        var s = LonePineScenario()
        s.osm.places[0].timeZoneIdentifier = "America/Los_Angeles"                 // Whitney Portal Overlook: stated by OSM (a fake source)
        s.osm.places[1].timeZoneIdentifier = "America/Los_Angeles"                 // Alabama Hills Viewpoint: OSM and POI agree
        s.poi.places[0].timeZoneIdentifier = "America/Los_Angeles"
        // Scenic Lookout (MapKit search) states nothing.
        let result = await s.engine(model: s.model()).discover(DiscoveryRequest(text: LonePineScenario.query))
        let byName = Dictionary(uniqueKeysWithValues: result.places.map { ($0.name, $0) })
        #expect(byName["Whitney Portal Overlook"]?.sourceTimeZoneIdentifier == "America/Los_Angeles")
        #expect(byName["Alabama Hills Viewpoint"]?.sourceTimeZoneIdentifier == "America/Los_Angeles" && byName["Alabama Hills Viewpoint"]?.sources.count == 2)
        #expect(byName["Scenic Lookout"] != nil && byName["Scenic Lookout"]?.sourceTimeZoneIdentifier == nil)
        // Nothing else fills it: a place located by a geocoder that stated no zone has none.
        #expect(byName["Mobius Arch Overlook"] != nil && byName["Mobius Arch Overlook"]?.sourceTimeZoneIdentifier == nil)
    }

    @Test func aDisagreementAndAnInvalidZoneReachTheRankedPlaceAsNoZone() async {
        var s = LonePineScenario()
        s.osm.places[1].timeZoneIdentifier = "America/Los_Angeles"
        s.poi.places[0].timeZoneIdentifier = "America/Denver"                      // the two sources of Alabama Hills Viewpoint disagree
        s.osm.places[0].timeZoneIdentifier = "Not/AZone"                          // Whitney Portal Overlook: an invalid identifier
        let result = await s.engine(model: s.model()).discover(DiscoveryRequest(text: LonePineScenario.query))
        let byName = Dictionary(uniqueKeysWithValues: result.places.map { ($0.name, $0) })
        #expect(byName["Alabama Hills Viewpoint"]?.sources.count == 2 && byName["Alabama Hills Viewpoint"]?.sourceTimeZoneIdentifier == nil)
        #expect(byName["Whitney Portal Overlook"] != nil && byName["Whitney Portal Overlook"]?.sourceTimeZoneIdentifier == nil)
    }

    @Test func aZoneTheGeocoderStatesForANamedPlaceItLocatesTravelsToo() async {
        var s = LonePineScenario()
        s.geocoder.answers["mobius arch overlook"] = [GeocodeResult(name: "Mobius Arch Overlook", coordinate: Coordinate(latitude: 36.6150, longitude: -118.1250),
                                                                    timeZoneIdentifier: "America/Los_Angeles")]
        let result = await s.engine(model: s.model()).discover(DiscoveryRequest(text: LonePineScenario.query))
        let mobius = result.places.first { $0.name == "Mobius Arch Overlook" }
        #expect(mobius?.coordinate.basis == .geocodedName && mobius?.sourceTimeZoneIdentifier == "America/Los_Angeles")
    }
}
