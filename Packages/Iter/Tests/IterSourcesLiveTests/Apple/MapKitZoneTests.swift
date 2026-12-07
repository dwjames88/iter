import Testing
import Foundation
import MapKit
import CoreLocation
import IterModel
import IterSources
@testable import IterSourcesLive

private let moab = Coordinate(latitude: 38.5733, longitude: -109.5498)
private let epoch = Date(timeIntervalSince1970: 1_800_000_000)

/// A MapKit map item's own `timeZone` becomes the candidate's `timeZoneIdentifier`; an item with none gives a candidate with none.
@Suite("AppleMapKit: the map item's time zone")
struct AppleMapKitZoneTests {
    private func item(_ name: String, zone: TimeZone?) -> MKMapItem {
        let item = MKMapItem(location: CLLocation(latitude: moab.latitude, longitude: moab.longitude), address: nil)
        item.name = name
        item.timeZone = zone
        return item
    }

    @Test func aMapItemThatStatesAZoneGivesACandidateThatStatesIt() throws {
        let record = MapItemRecord(item("Mesa Arch Beach", zone: TimeZone(identifier: "America/Denver")))
        #expect(record.timeZoneIdentifier == "America/Denver")
        let c = try #require(MapKitPlaceMapping.candidate(from: record, source: .appleSearch, fetchedAt: epoch, licence: nil))
        #expect(c.timeZoneIdentifier == "America/Denver")
    }

    @Test func aMapItemThatStatesNoneGivesACandidateWithNone() throws {
        let c = try #require(MapKitPlaceMapping.candidate(from: MapItemRecord(item("Cafe", zone: nil)), source: .appleSearch, fetchedAt: epoch, licence: nil))
        #expect(c.timeZoneIdentifier == nil)
    }

    @Test func aRecordBuiltByHandPassesItsZoneStraightThrough() throws {
        let r = MapItemRecord(name: "X", coordinate: moab, identifier: "I1", timeZoneIdentifier: "America/Phoenix")
        let c = try #require(MapKitPlaceMapping.candidate(from: r, source: .applePOI, fetchedAt: epoch, licence: nil))
        #expect(c.timeZoneIdentifier == "America/Phoenix" && c.externalID == "I1")
    }

    @Test func theGeocodeResultStillCarriesItToo() {
        let r = MapItemRecord(name: "X", coordinate: moab, timeZoneIdentifier: "America/Denver")
        #expect(MapKitPlaceMapping.geocodeResult(from: r).timeZoneIdentifier == "America/Denver")
    }
}
