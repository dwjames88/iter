import Foundation
import Testing
import IterModel
import IterSources
import IterStore
@testable import IterFeatures

/// A result that is a place you already saved (or made) is that place: the row says Saved and the card acts on the one record. "The
/// same place" is the same folded name AND within 1,500 m (the discovery pipeline's own same-name radius), never either alone.
@MainActor
@Suite("FindModel: a result you already have") struct FindSavedResultTests {
    /// The fixture's "Mesa Arch" result sits at 38.3884, -109.8680 (merged from OpenStreetMap and Apple Maps).
    static let found = FindFixtures.mesaArch
    /// One degree of latitude is about 111,195 m.
    static func north(_ metres: Double) -> Coordinate { Coordinate(latitude: found.latitude + metres / 111_195, longitude: found.longitude) }

    private func saved(_ name: String, at c: Coordinate, in r: Rig, origin: PlaceOrigin = .scout) -> Place {
        let place = Place(name: name, locality: "Saved elsewhere", coordinate: c, timeZoneIdentifier: "America/Denver", category: .landscape, origin: origin)
        r.library.places.setSaved(place, true)
        return place
    }

    private func mesaRow(_ r: Rig) throws -> FindRow { try #require(r.model.rows.first { $0.name == "Mesa Arch" }) }

    @Test func aResultThatMatchesASavedPlaceIsThatPlaceAndSaysSaved() async throws {
        let r = try Rig()
        let place = saved("Mesa Arch", at: Self.north(400), in: r)
        await r.search()
        let row = try mesaRow(r)
        #expect(row.isSaved)
        r.model.select(row.id)
        #expect(r.model.card?.place.id == place.id, "the library's own record, not a fresh copy")
        #expect(r.model.card?.isSaved == true && r.model.card?.kind == .saved)
    }

    @Test func saveThenUnsaveOnTheCardActsOnTheOneRecordNeverMakingASecond() async throws {
        let r = try Rig()
        _ = saved("Mesa Arch", at: Self.north(400), in: r)
        await r.search()
        r.model.select(try mesaRow(r).id)
        func count() -> Int { r.library.places.savedPlaces().filter { $0.name == "Mesa Arch" }.count }
        var counts = [count()]
        await r.model.setSaved(false)
        counts.append(count())
        await r.model.setSaved(true)
        counts.append(count())
        #expect(counts == [1, 0, 1], "saved, unsaved, saved again: one record at a time, never two")
        #expect(r.library.places.savedPlaces().filter { $0.name == "Mesa Arch" }.count <= 1)
        await r.model.setSaved(false)
        await r.model.setSaved(false)
        #expect(count() == 0, "unsaving twice is still one step")
    }

    @Test func theSameNameBeyondTheRadiusIsAnotherPlace() async throws {
        let r = try Rig()
        let far = saved("Mesa Arch", at: Self.north(1_700), in: r)
        await r.search()
        let row = try mesaRow(r)
        #expect(!row.isSaved)
        r.model.select(row.id)
        #expect(r.model.card?.place.id != far.id && r.model.card?.isSaved == false)
    }

    @Test func theRadiusIs1500MetresOfStraightLine() async throws {
        let inside = try Rig()
        let a = saved("Mesa Arch", at: Self.north(1_450), in: inside)
        await inside.search()
        #expect(try mesaRow(inside).isSaved)
        inside.model.select(try mesaRow(inside).id)
        #expect(inside.model.card?.place.id == a.id)
        let outside = try Rig()
        _ = saved("Mesa Arch", at: Self.north(1_550), in: outside)
        await outside.search()
        #expect(try !mesaRow(outside).isSaved)
        #expect(FindModel.samePlaceRadiusMeters == 1_500)
    }

    @Test func aDifferentNameInsideTheRadiusIsNotTheSamePlace() async throws {
        let r = try Rig()
        let near = saved("Mesa Arch Trailhead", at: Self.north(30), in: r)
        _ = saved("Mesa Arches", at: Self.north(10), in: r)
        await r.search()
        let row = try mesaRow(r)
        #expect(!row.isSaved, "distance alone never matches")
        r.model.select(row.id)
        #expect(r.model.card?.place.id != near.id)
    }

    @Test func aPlaceYouMadeYourselfWithTheSameNameAndPositionMatchesToo() async throws {
        let r = try Rig()
        r.library.places.createUserSpot(name: "Mesa Arch", locality: "Mine", coordinate: Self.north(60), timeZoneIdentifier: "America/Denver", category: .landscape)
        let own = try #require(r.library.places.savedPlaces().first { $0.name == "Mesa Arch" })
        await r.search()
        #expect(try mesaRow(r).isSaved)
        r.model.select(try mesaRow(r).id)
        #expect(r.model.card?.place.id == own.id && r.model.card?.place.origin == .user)
    }

    @Test func whenSeveralMatchTheNearestWinsAndNameFoldingIgnoresCaseAccentsAndPunctuation() async throws {
        let r = try Rig()
        let farther = saved("Mesa Arch", at: Self.north(1_200), in: r)
        let nearer = saved("MÉSA  arch (Canyonlands)", at: Self.north(500), in: r)
        await r.search()
        r.model.select(try mesaRow(r).id)
        #expect(r.model.card?.place.id == nearer.id && nearer.id != farther.id)
        #expect(FindModel.comparableName("Devil's Garden (Arches)") == "devils garden")
        #expect(FindModel.comparableName("  Mesa   Arch ") == "mesa arch" && FindModel.comparableName("Café Arch") == "cafe arch")
    }

    @Test func resultsThatMatchNothingBehaveAsTheyAlwaysDid() async throws {
        let r = try Rig()
        await r.search()
        #expect(r.model.rows.allSatisfy { !$0.isSaved })
        r.model.select(try mesaRow(r).id)
        #expect(r.model.card?.isSaved == false && r.model.card?.kind == .discovered)
        await r.model.setSaved(true)
        #expect(r.library.places.savedPlaces().filter { $0.name == "Mesa Arch" }.count == 1)
        #expect(try mesaRow(r).isSaved)
    }
}
