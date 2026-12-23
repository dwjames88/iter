import Foundation
import Testing
import IterModel
@testable import IterStore

/// A charging stop holds no typed price, in the store itself: on every write, on a library undo or redo, and on importing a trip file
/// in either form, merged or as a copy. A role this build does not know keeps its price, as it keeps the role. A store upgraded from V5
/// has no role or price to clear (`V5toV6Tests`, `V5FixtureTests`: every stop's costs are the defaults), and every later write passes
/// through the one rule, so opening a store has nothing to clear either.
@MainActor
@Suite struct ChargeStopPriceTests {
    static let setAt = Date(timeIntervalSince1970: 1_812_500_000)
    static let fuel = StoredStopCosts(roleRaw: "fuel", fuelPriceMilli: 3_199, fuelPriceSetAt: setAt, fuelPriceGradeRaw: "regular")

    /// `fuel`, its price included, under another stored role.
    static func role(_ raw: String?) -> StoredStopCosts {
        var costs = fuel
        costs.roleRaw = raw
        return costs
    }

    /// The rule alone: the role Charge loses its price, all three columns of it, and nothing else; every other role keeps it.
    @Test func onlyTheRoleChargeLosesItsPriceAndOnlyItsPrice() {
        var charging = TripFileFormTests.booked
        charging.roleRaw = StoredStopCosts.chargeRoleRaw
        let expected = charging
        charging.fuelPriceMilli = 3_199
        charging.fuelPriceSetAt = Self.setAt
        charging.fuelPriceGradeRaw = "premium"
        #expect(charging.droppingPriceAtCharge() == expected)
        #expect(StoredStopCosts(roleRaw: "charge", fuelPriceGradeRaw: "e85").droppingPriceAtCharge() == StoredStopCosts(roleRaw: "charge"))
        // A role that refills nothing, no role, and roles this build does not know: a raw value is read exactly.
        for raw in ["fuel", "lodging", nil, "battery-swap", "Charge", " charge"] as [String?] {
            #expect(Self.role(raw).droppingPriceAtCharge() == Self.role(raw), "\(raw ?? "no role")")
        }
    }

    /// A write gives a charging stop no price, and a price given to one alone is no write: nothing changes, nothing is stamped.
    @Test func aChargingStopIsWrittenWithoutAPrice() throws {
        let side = try TripFileFormTests.Side(clockStart: 1_812_000_000)
        let costs = side.library.costs
        #expect(costs.setStop(Self.role("charge"), for: side.stayID))
        #expect(costs.stop(side.stayID) == StoredStopCosts(roleRaw: "charge"))
        let revision = side.library.revision
        let stamped = try #require(side.library.trips.trip(id: side.tripID)).updatedAt
        #expect(!costs.setStop(Self.role("charge"), for: side.stayID))
        #expect(side.library.revision == revision && side.library.trips.trip(id: side.tripID)?.updatedAt == stamped)
        #expect(costs.setStop(Self.role("battery-swap"), for: side.stayID))
        #expect(costs.stop(side.stayID) == Self.role("battery-swap"), "a role this build does not know keeps its price")
    }

    /// An import made a charging stop Fuel, changing only its role; a price is typed there since. The import's undo puts back only the
    /// role it changed, and Charge keeps no price; its redo makes the stop Fuel again, with no price.
    @Test func aLibraryUndoThatMakesAStopChargeAgainLeavesNoPrice() throws {
        let f = try LibraryUndoCostsTests.Fixture()
        let libby = f.stops[0].id
        f.library.costs.setStop(StoredStopCosts(roleRaw: "charge"), for: libby)
        var newer = try #require(f.library.trips.value(id: f.trip.id))
        newer.updatedAt = Date(timeIntervalSince1970: 1_900_000_000)
        let index = try #require(newer.stops.firstIndex { $0.id == libby })
        newer.stops[index].costs = StoredStopCosts(roleRaw: "fuel")
        f.undo.beginUndoGrouping()
        f.library.importMerging(ITERFileV2.library(trips: [newer], places: [], folders: [], tombstones: [], exportedAt: newer.updatedAt))
        f.undo.endUndoGrouping()
        #expect(f.library.costs.stop(libby) == StoredStopCosts(roleRaw: "fuel"))
        f.library.costs.setStop(Self.fuel, for: libby)
        f.undo.undo()
        #expect(f.library.costs.stop(libby) == StoredStopCosts(roleRaw: "charge"))
        f.undo.redo()
        #expect(f.library.costs.stop(libby) == StoredStopCosts(roleRaw: "fuel"))
    }

    /// A trip file whose stay is a charging stop with a price (as a build before this rule could write it), in either form: merged over
    /// his older copy, and imported as a new trip, the stop comes in as Charge with no price; in a shared file the stay's booking text
    /// is this device's on the merge and empty on the copy, as for any stop. A role this build does not know comes in with its price.
    @Test(arguments: [ITERFileV2.TripForm.complete, .shared])
    func importingATripFileKeepsNoPriceAtAChargingStop(_ form: ITERFileV2.TripForm) throws {
        let sender = try TripFileFormTests.Side(clockStart: 1_812_000_000)
        let place = Place(name: "Columbia Falls", coordinate: Coordinate(latitude: 48.37, longitude: -114.18),
                          timeZoneIdentifier: "America/Denver", category: .street, origin: .user)
        let trip = try #require(sender.library.trips.trip(id: sender.tripID))
        let other = sender.library.trips.addStop(place, to: trip, day: 1).id
        sender.library.costs.setStop(Self.role("battery-swap"), for: other)
        let local = TripFileFormTests.Side(copying: sender, into: try TripFileFormTests.Side(clockStart: 1_811_000_000))
        var value = try #require(sender.library.trips.value(id: sender.tripID))
        value.updatedAt = Date(timeIntervalSince1970: 1_900_000_000)
        let stay = try #require(value.stops.firstIndex { $0.id == sender.stayID })
        value.stops[stay].costs?.roleRaw = "charge"
        value.stops[stay].costs?.fuelPriceMilli = 3_199
        value.stops[stay].costs?.fuelPriceSetAt = Self.setAt
        value.stops[stay].costs?.fuelPriceGradeRaw = "regular"
        let file = try ITERFileV2.decode(ITERFileV2.trip(value, exportedAt: value.updatedAt, form: form).encoded())
        #expect(file.trips.first?.stops.first { $0.id == sender.stayID }?.costs?.fuelPriceMilli == 3_199, "the file carries the price")

        var charging = TripFileFormTests.booked
        charging.roleRaw = "charge"
        let plan = local.library.importMerging(file)
        #expect(plan.trips.updates.count == 1)
        #expect(local.library.costs.stop(sender.stayID) == charging)
        #expect(local.library.costs.stop(other) == Self.role("battery-swap"))

        let elsewhere = try TripFileFormTests.Side(clockStart: 1_811_000_000)
        let copy = try #require(elsewhere.library.importAsCopy(.v2(file)).first)
        #expect(copy.orderedStops.map(\.costs) == [form == .shared ? charging.withoutPrivateFields : charging, Self.role("battery-swap")])
    }
}
